module sr5

import RedLogger.*
import RedFunctions.Json.*
import sr5.Ui.*

// A mission tied to one turf. Config comes from `missions` in
// turf_config.json; all runtime state is quest facts, so it is saved and
// rolled back together with the quest graph.
//
//   <id>_open    script -> graph: 1 = may start
//   <id>_result  graph -> script: 1 = won, 2 = lost (script resets it to 0)
//   <id>_active  graph -> script: 1 while being played (blocks switching gangs)
//   <id>_done    script only: has been won before
//   <id>_known   script only: has been opened or closed at least once
//
// Ids are baked into saves: never rename one that has shipped.
//
// Optional config key `against`: "owner", "challenger" or a gang id. The
// mission's score then moves points between the player's gang and that gang
// only (FactionScoreCard.Transfer); without it, the proportional rebalance.
public class TurfMission {
    private let m_id: String;
    private let m_subdistrict: Int32;
    private let m_repeatable: Bool;
    private let m_win: Int32;
    private let m_lose: Int32;
    private let m_against: ref<MissionOpponent>;

    private let m_system: wref<TurfSystem>;
    private let m_listenerId: Uint32;
    private let m_listening: Bool;

    // Map pin, shown while open. Optional config key `pin`:
    //   { "icon": "gang_operation", "x": 0.0, "y": 0.0, "z": 0.0 }
    private let m_pinIcon: CName;
    private let m_pinPosition: Vector4;
    private let m_hasPin: Bool;
    private let m_pinId: NewMappinID;
    private let m_pinShown: Bool;

    // ---- Override these in a mission class (config key `class`) ----

    // Read extra config keys.
    protected func OnConfigure(map: ref<JsonMap>) -> Void {}

    // Who the score is taken from when the config has no `against` key.
    // Null = proportional rebalance.
    protected func DefaultOpponent() -> ref<MissionOpponent> {
        return null;
    }

    // Open or close to match the turf. Runs on load, daily, and when the
    // turf's score or owner changes. Base: open once, the first time seen.
    public func Evaluate(turf: wref<Turf>) -> Void {
        if this.Read(this.KnownFact()) == 0 {
            this.Open();
        }
    }

    // The player just lost this turf.
    public func OnTurfLost(turf: wref<Turf>) -> Void {
        if this.m_repeatable {
            this.Open();
        }
    }

    // The player just switched gangs; scores and ownership now read as the
    // new gang's. Reopens finished repeatables unless the new gang owns it.
    public func OnGangSwitched(turf: wref<Turf>) -> Void {
        if this.m_repeatable && !this.m_system.IsPlayerTurf(turf) {
            this.Open();
        }
    }

    protected func OnOpened() -> Void {}
    protected func OnClosed() -> Void {}

    // Run after the score has been applied.
    protected func OnWon(turf: wref<Turf>) -> Void {}
    protected func OnLost(turf: wref<Turf>) -> Void {}

    // ----------------------------------------------------------------

    // Config `class` -> object. Add a line for every mission class.
    private static func Make(className: String) -> ref<TurfMission> {
        if Equals(className, "") { return new TurfMission(); }
        if Equals(className, "Flashpoint") { return new Flashpoint(); }

        RedLog.AppendLevel("sr5", "ERROR", "Unknown mission class " + className);
        return null;
    }

    // Null if the entry has no id or a bad class.
    public static func Deserialize(map: ref<JsonMap>, subdistrictId: Int32, system: wref<TurfSystem>) -> ref<TurfMission> {
        if !IsDefined(map) || Equals(map.Text("id", ""), "") {
            return null;
        }
        let self: ref<TurfMission> = TurfMission.Make(map.Text("class", ""));
        if !IsDefined(self) {
            return null;
        }
        self.m_id = map.Text("id", "");
        self.m_subdistrict = subdistrictId;
        self.m_repeatable = map.Bool("repeatable", false);
        self.m_win = map.Int("win", 0);
        self.m_lose = map.Int("lose", 0);
        if map.Contains("against") {
            self.m_against = MissionOpponent.Parse(map);
            if !IsDefined(self.m_against) {
                RedLog.AppendLevel("sr5", "ERROR", "Mission " + self.m_id
                    + " has an unknown \"against\"; use \"owner\", \"challenger\" or a gang id");
            }
        } else {
            self.m_against = self.DefaultOpponent();
        }
        self.m_system = system;
        self.LoadPin(map);
        self.OnConfigure(map);
        return self;
    }

    public final func GetId() -> String {
        return this.m_id;
    }

    public final func GetSubdistrict() -> Int32 {
        return this.m_subdistrict;
    }

    public final func IsOpen() -> Bool {
        return this.Read(this.OpenFact()) != 0;
    }

    // Being played, or finished with the result not handled yet.
    public final func IsActive() -> Bool {
        return this.Read(this.Fact("_active")) != 0 || this.Read(this.ResultFact()) != 0;
    }

    public final func IsDone() -> Bool {
        return this.Read(this.DoneFact()) != 0;
    }

    public final func CanOpen() -> Bool {
        return this.m_repeatable || !this.IsDone();
    }

    public final func Open() {
        this.Write(this.KnownFact(), 1);
        if this.CanOpen() && !this.IsOpen() {
            this.Write(this.OpenFact(), 1);
            this.OnOpened();
        }
        this.UpdatePin();
    }

    // An attempt already underway still finishes and scores.
    public final func Close() {
        this.Write(this.KnownFact(), 1);
        if this.IsOpen() {
            this.Write(this.OpenFact(), 0);
            this.OnClosed();
        }
        this.UpdatePin();
    }

    public final func StartListening() {
        if !this.m_listening {
            this.m_listenerId = this.Quests().RegisterListener(this.ResultFact(), this, n"OnResult");
            this.m_listening = true;
        }
    }

    public final func StopListening() {
        this.RemovePin();
        let quests: ref<QuestsSystem> = this.Quests();
        if this.m_listening && IsDefined(quests) {
            quests.UnregisterListener(this.ResultFact(), this.m_listenerId);
        }
        this.m_listening = false;
    }

    // Picks up a result that arrived before the turf was loaded; otherwise
    // brings the mission in line with the turf.
    public final func Sync(turf: wref<Turf>) {
        let pending: Int32 = this.Read(this.ResultFact());
        if pending != 0 {
            // Don't Evaluate() too: the graph must get to see _open at 0.
            this.HandleResult(pending);
        } else {
            this.Evaluate(turf);
        }
        // already open in the save: nothing above had to change
        this.UpdatePin();
    }

    private final func LoadPin(map: ref<JsonMap>) {
        if !map.Contains("pin") {
            return;
        }
        let pin: ref<JsonMap> = map.Map("pin");
        if !IsDefined(pin) || !pin.Contains("x") || !pin.Contains("y") || !pin.Contains("z") {
            RedLog.AppendLevel("sr5", "ERROR", "Mission " + this.m_id + " has a pin without x, y and z");
            return;
        }
        this.m_pinIcon = StringToName(pin.Text("icon", "gang_operation"));
        this.m_pinPosition = new Vector4(pin.Float("x", 0.0), pin.Float("y", 0.0), pin.Float("z", 0.0), 1.0);
        this.m_hasPin = true;
    }

    private final func UpdatePin() {
        if !this.m_hasPin || Equals(this.m_pinShown, this.IsOpen()) {
            return;
        }
        if this.m_pinShown {
            this.RemovePin();
        } else {
            this.m_pinId = Sr5Pins.Add(GetGameInstance(), this.m_pinIcon, this.m_pinPosition);
            this.m_pinShown = true;
        }
    }

    private final func RemovePin() {
        if this.m_pinShown && IsDefined(GameInstance.GetMappinSystem(GetGameInstance())) {
            Sr5Pins.Remove(GetGameInstance(), this.m_pinId);
        }
        this.m_pinShown = false;
    }

    protected cb func OnResult(value: Int32) -> Bool {
        this.HandleResult(value);
        return false;
    }

    private final func HandleResult(value: Int32) {
        // Not ready: leave the fact set, Sync() will pick it up.
        if value == 0 || !IsDefined(this.m_system) || !IsDefined(this.m_system.GetTurfBySubdistrict(this.m_subdistrict)) {
            return;
        }
        // Consume first so it can't pay twice.
        this.Write(this.ResultFact(), 0);
        if value != 1 && value != 2 {
            RedLog.AppendLevel("sr5", "ERROR", "Mission " + this.m_id + " sent unknown result " + IntToString(value));
            return;
        }
        if value == 1 {
            this.Write(this.DoneFact(), 1);
        }
        // Score while still open, so the score change can't reopen this
        // mission before the graph has seen _open at 0.
        // Also before OnWon(), so "owner" still means the defeated owner.
        this.m_system.ApplyMissionScore(this.m_subdistrict, value == 1 ? this.m_win : this.m_lose, this.m_against);
        this.Close();

        let turf: wref<Turf> = this.m_system.GetTurfBySubdistrict(this.m_subdistrict);
        if value == 1 {
            this.OnWon(turf);
        } else {
            this.OnLost(turf);
        }
    }

    // Facts are the only state that survives a load; fields don't.
    protected final func GetSystem() -> wref<TurfSystem> {
        return this.m_system;
    }

    protected final func Fact(suffix: String) -> CName {
        return StringToName(this.m_id + suffix);
    }

    private final func OpenFact() -> CName {
        return this.Fact("_open");
    }

    private final func ResultFact() -> CName {
        return this.Fact("_result");
    }

    private final func DoneFact() -> CName {
        return this.Fact("_done");
    }

    private final func KnownFact() -> CName {
        return this.Fact("_known");
    }

    private final func Quests() -> ref<QuestsSystem> {
        return GameInstance.GetQuestsSystem(GetGameInstance());
    }

    protected final func Read(fact: CName) -> Int32 {
        return this.Quests().GetFact(fact);
    }

    protected final func Write(fact: CName, value: Int32) {
        this.Quests().SetFact(fact, value);
    }
}

// The gang a mission's score is taken from (config key `against`), resolved
// when the result arrives. Loner = no one: the score is rebalanced instead.
abstract public class MissionOpponent {
    public func Resolve(turf: wref<Turf>, system: wref<TurfSystem>) -> FactionIdentifier;

    // "owner", "challenger" or a gang id (number or numeric string).
    // Null if the value is none of those.
    public static func Parse(map: ref<JsonMap>) -> ref<MissionOpponent> {
        let text: String = map.Text("against", "");
        if Equals(text, "owner") { return new OwnerOpponent(); }
        if Equals(text, "challenger") { return new ChallengerOpponent(); }

        let id: Int32 = Equals(text, "") ? map.Int("against", 0) : StringToInt(text, 0);
        let gang: FactionIdentifier = MakeFactionIdentifier(id);
        if Equals(gang, FactionIdentifier.Loner) {
            return null;
        }
        return GangOpponent.Create(gang);
    }
}

public class OwnerOpponent extends MissionOpponent {
    public func Resolve(turf: wref<Turf>, system: wref<TurfSystem>) -> FactionIdentifier {
        return IsDefined(turf) ? turf.GetOwner() : FactionIdentifier.Loner;
    }
}

public class ChallengerOpponent extends MissionOpponent {
    public func Resolve(turf: wref<Turf>, system: wref<TurfSystem>) -> FactionIdentifier {
        return IsDefined(system) ? system.GetChallenger(turf) : FactionIdentifier.Loner;
    }
}

public class GangOpponent extends MissionOpponent {
    private let m_gang: FactionIdentifier;

    public static func Create(gang: FactionIdentifier) -> ref<GangOpponent> {
        let self: ref<GangOpponent> = new GangOpponent();
        self.m_gang = gang;
        return self;
    }

    public func Resolve(turf: wref<Turf>, system: wref<TurfSystem>) -> FactionIdentifier {
        return this.m_gang;
    }
}
