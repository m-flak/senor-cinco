module sr5

import RedLogger.*
import RedFunctions.Json.*
import RedFunctions.Storage.*

public struct TurfAlgoVars {
    public let isCoreTurf: Bool;
    public let chaosCoefficient: Float;
    public let decayCoefficient: Float;
    public let floor: Int32;
}

public class Turf {
    private let m_vars: TurfAlgoVars;
    private let m_scorecard: ref<FactionScoreCard>;

    // Config key, e.g. "little_china"
    private let m_name: String;

    private let m_owner: FactionIdentifier;
    private let m_homeGang: FactionIdentifier;
    private let m_district: Int32;
    private let m_subdistrict: Int32;
    private let m_lastvisited: Int32;

    // Derived, never saved: Loner = not contested. Only RecomputeChallenger()
    // writes it, so per-frame readers get a field read.
    private let m_challenger: FactionIdentifier;

    // Derived at init/load: this subdistrict's District record, for
    // VanillaGangSync. TDBID.None() if it has none.
    private let m_districtRecord: TweakDBID;

    // This turf's missions, owned by TurfSystem. Rebuilt by LinkMissions().
    private let m_missions: [wref<TurfMission>];

    // Slot = TurfStateKind; null where none. Saved.
    private let m_states: [ref<TurfState>];

    // Derived at init/load from the config's "neighbors" pairs.
    private let m_neighbors: [wref<Turf>];

    // Fraction of a point of decay not yet applied. Saved; reset on visit
    // and on gang switch.
    private let m_decayCarry: Float;

    // Config "contestWinsNeeded" for this turf; 0 = the global value.
    private let m_winsNeeded: Int32;

    public static func Deserialize(map: ref<JsonMap>, opt name: String) -> ref<Turf> {
        if !IsDefined(map) {
            return null;
        }
        let self: ref<Turf> = new Turf();
        self.m_name = name;

        let algo: ref<JsonMap> = map.Map("algo");
        // positional: isCoreTurf, chaosCoefficient, decayCoefficient, floor
        self.m_vars = new TurfAlgoVars(
            algo.Bool("core", false),
            algo.Float("chaosCoeff", 0.1),
            algo.Float("decayCoeff", 0.1),
            algo.Int("floor", 25)
        );
        self.m_scorecard = 
            FactionScoreCard.Deserialize(map.Map("reinforcementScores"));

        if map.Contains("owner") {
            self.m_owner = MakeFactionIdentifier(map.Int("owner", 0));
        } else {
            self.m_owner = MakeFactionIdentifier(map.Int("homeGang", 0));
        }
        self.m_homeGang = MakeFactionIdentifier(map.Int("homeGang", 0));
        self.m_district = map.Int("districtId", 0);
        self.m_subdistrict = map.Int("subdistrictId", 0);
        self.m_lastvisited = map.Int("lastVisited", 0);
        self.m_decayCarry = map.Float("decayCarry", 0.0);
        self.m_winsNeeded = Max(0, map.Int("contestWinsNeeded", 0));

        ArrayResize(self.m_states, EnumInt(TurfStateKind.Count));
        let states: ref<JsonList> = map.List("states");
        let i: Int32 = 0;
        while IsDefined(states) && i < states.Size() {
            let state: ref<TurfState> = TurfState.Load(states.MapAt(i));
            if IsDefined(state) {
                self.m_states[EnumInt(state.GetKind())] = state;
            }
            i += 1;
        }

        return self;
    }

    public static func Serialize(turf: ref<Turf>) -> ref<JsonMap> {
        let root: ref<JsonMap> = JsonMap.Make();
        let algo: ref<JsonMap> = JsonMap.Make();

        algo.PutBool("core", turf.m_vars.isCoreTurf);
        algo.PutFloat("chaosCoeff", turf.m_vars.chaosCoefficient);
        algo.PutFloat("decayCoeff", turf.m_vars.decayCoefficient);
        algo.PutInt("floor", turf.m_vars.floor);
        root.Put("algo", algo);

        root.Put(
            "reinforcementScores",
            FactionScoreCard.Serialize(turf.m_scorecard)
        );

        root.PutInt("owner", EnumInt(turf.m_owner));
        root.PutInt("homeGang", EnumInt(turf.m_homeGang));
        root.PutInt("districtId", turf.m_district);
        root.PutInt("subdistrictId", turf.m_subdistrict);
        root.PutInt("lastVisited", turf.m_lastvisited);
        root.PutFloat("decayCarry", turf.m_decayCarry);
        if turf.m_winsNeeded > 0 {
            root.PutInt("contestWinsNeeded", turf.m_winsNeeded);
        }

        let states: ref<JsonList> = JsonList.Make();
        for state in turf.m_states {
            if IsDefined(state) {
                states.Push(state.Save());
            }
        }
        root.Put("states", states);

        return root;
    }

    public final func GetVariables() -> TurfAlgoVars {
        return this.m_vars;
    }

    public final func GetScoreCard() -> wref<FactionScoreCard> {
        return this.m_scorecard;
    }

    public final func GetName() -> String {
        return this.m_name;
    }

    public final func GetMissions() -> [wref<TurfMission>] {
        return this.m_missions;
    }

    public final func ClearMissions() {
        ArrayClear(this.m_missions);
    }

    public final func LinkMission(mission: wref<TurfMission>) {
        ArrayPush(this.m_missions, mission);
    }

    public final func GetDistrict() -> Int32 {
        return this.m_district;
    }

    public final func GetSubdistrict() -> Int32 {
        return this.m_subdistrict;
    }

    public final func GetOwner() -> FactionIdentifier {
        return this.m_owner;
    }

    public final func SetOwner(faction: FactionIdentifier) {
        this.m_owner = faction;
    }

    public final func GetHomeGang() -> FactionIdentifier {
        return this.m_homeGang;
    }

    public final func GetChallenger() -> FactionIdentifier {
        return this.m_challenger;
    }

    // After any change to the scores or the owner. O(gangs). True if the
    // challenger is now a different gang (or contested state changed).
    public final func RecomputeChallenger(margin: Int32) -> Bool {
        let before: FactionIdentifier = this.m_challenger;
        if IsDefined(this.m_scorecard) {
            this.m_challenger = this.m_scorecard.GetChallenger(this.m_owner, margin);
        } else {
            this.m_challenger = FactionIdentifier.Loner;
        }
        return NotEquals(before, this.m_challenger);
    }

    public final func GetDistrictRecord() -> TweakDBID {
        return this.m_districtRecord;
    }

    public final func SetDistrictRecord(record: TweakDBID) {
        this.m_districtRecord = record;
    }

    public final func MarkVisited() {
        this.m_lastvisited = Turf.Now();
        this.m_decayCarry = 0.0;
    }

    public final func GetWinsNeeded() -> Int32 {
        return this.m_winsNeeded;
    }

    // ---- Decay ----

    // Adds `amount` to the carried fraction and returns the whole points
    // now due; the fraction stays for later days.
    public final func TakeDecay(amount: Float) -> Int32 {
        this.m_decayCarry += amount;
        let whole: Int32 = FloorF(this.m_decayCarry);
        this.m_decayCarry -= Cast<Float>(whole);
        return whole;
    }

    public final func ResetDecayCarry() {
        this.m_decayCarry = 0.0;
    }

    // ---- States ----

    public final func GetState(kind: TurfStateKind) -> wref<TurfState> {
        return this.m_states[EnumInt(kind)];
    }

    public final func GetContest() -> wref<ContestState> {
        return this.m_states[EnumInt(TurfStateKind.Contest)] as ContestState;
    }

    // Puts the state in its kind's slot and starts its pending phase.
    public final func StartState(state: ref<TurfState>, sys: wref<TurfSystem>) {
        this.m_states[EnumInt(state.GetKind())] = state;
        state.Begin(this, sys);
    }

    // One game day for every state here; drops the ones that ended.
    public final func AdvanceStates(sys: wref<TurfSystem>) {
        let k: Int32 = 0;
        while k < ArraySize(this.m_states) {
            let state: ref<TurfState> = this.m_states[k];
            if IsDefined(state) {
                state.Advance(this, sys);
                if state.IsEnded() {
                    this.m_states[k] = null;
                }
            }
            k += 1;
        }
    }

    public final func BlocksContest() -> Bool {
        for state in this.m_states {
            if IsDefined(state) && state.BlocksContest() {
                return true;
            }
        }
        return false;
    }

    // For the log: one line with everything the sim knows about this turf.
    public final func Snapshot() -> String {
        let line: String = this.m_name + " | owner " + DescribeFactionIdentifier(EnumInt(this.m_owner))
            + " | challenger " + DescribeFactionIdentifier(EnumInt(this.m_challenger))
            + " | " + (IsDefined(this.m_scorecard) ? this.m_scorecard.Describe() : "no scorecard");
        for state in this.m_states {
            if IsDefined(state) {
                line += " | " + TurfState.KindKey(state.GetKind()) + " " + TurfState.PhaseKey(state.GetPhase());
            }
        }
        if this.m_decayCarry > 0.0 {
            line += " | carry " + FloatToStringPrec(this.m_decayCarry, 2);
        }
        return line;
    }

    // ---- Neighbours ----

    public final func GetNeighbors() -> [wref<Turf>] {
        return this.m_neighbors;
    }

    public final func ClearNeighbors() {
        ArrayClear(this.m_neighbors);
    }

    public final func AddNeighbor(turf: wref<Turf>) {
        if !ArrayContains(this.m_neighbors, turf) {
            ArrayPush(this.m_neighbors, turf);
        }
    }

    public final func NotVisitedFor(days: Int32) -> Bool {
        return this.m_lastvisited < Turf.Now() - days * 86400;
    }

    private static func Now() -> Int32 {
        return GameTime.GetSeconds(GameInstance.GetTimeSystem(GetGameInstance()).GetGameTime());
    }
}

// Simulation trace: everything the turf sim decides, at DEBUG, so a playtest
// log can say why something happened. Problems go to ERROR instead.
public func Sr5Trace(line: String) {
    RedLog.AppendLevel("sr5", "DEBUG", line);
}

public class IPayload {
    public const final func Get() -> ref<IPayload> {
        return this;
    }
}

abstract public class TurfActEvent {
    protected func ExecuteInternal(opt payload: ref<IPayload>);

    protected func Precondition(opt payload: ref<IPayload>) -> Bool;
    
    public func Execute(opt payload: ref<IPayload>) {
        if this.Precondition(payload) {
            this.ExecuteInternal(payload);
        }
    }
}

public class TurfPayload extends IPayload {
    public let turf: wref<Turf>;
    public let faction: FactionIdentifier; // the player's

    public static func Create(turf: wref<Turf>, faction: FactionIdentifier) -> ref<TurfPayload> {
        let self: ref<TurfPayload> = new TurfPayload();
        self.turf = turf;
        self.faction = faction;
        return self;
    }
}

// The player's turf lost a contest to `rival`.
public class TurfLossPayload extends TurfPayload {
    public let rival: FactionIdentifier;
    // points the rival takes from the player's gang
    public let points: Int32;

    public static func Create(turf: wref<Turf>, faction: FactionIdentifier, rival: FactionIdentifier, points: Int32) -> ref<TurfLossPayload> {
        let self: ref<TurfLossPayload> = new TurfLossPayload();
        self.turf = turf;
        self.faction = faction;
        self.rival = rival;
        self.points = points;
        return self;
    }
}

// Relic-malfunction style warnings for the player's own turf.
public abstract class TurfAlerts {
    // "little_china" -> "LITTLE CHINA"
    public static func TurfTitle(turf: wref<Turf>) -> String {
        return IsDefined(turf) ? StrUpper(StrReplaceAll(turf.GetName(), "_", " ")) : "";
    }

    public static func Warn(text: String) {
        let msg: SimpleScreenMessage;
        msg.isShown = true;
        msg.duration = 5.0;
        msg.message = text;
        msg.type = SimpleMessageType.Relic;
        GameInstance.GetBlackboardSystem(GetGameInstance())
            .Get(GetAllBlackboardDefs().UI_Notifications)
            .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(msg), true);
    }
}

// Hands the turf to the contest's challenger, which takes `points` from the
// player's gang (not below the turf's floor) with a targeted Transfer, and
// shows a "<TURF> LOST" warning.
public class TurfLossEvent extends TurfActEvent {
    protected func Precondition(opt payload: ref<IPayload>) -> Bool {
        let p: ref<TurfLossPayload> = payload as TurfLossPayload;
        return IsDefined(p) && IsDefined(p.turf) && IsDefined(p.turf.GetScoreCard())
            && Equals(p.turf.GetOwner(), p.faction)
            && NotEquals(p.rival, FactionIdentifier.Loner);
    }

    protected func ExecuteInternal(opt payload: ref<IPayload>) {
        let p: ref<TurfLossPayload> = payload as TurfLossPayload;
        let moved: Int32 = p.turf.GetScoreCard().Transfer(p.faction, p.rival, p.points, p.turf.GetVariables().floor);
        Sr5Trace("Turf lost " + p.turf.GetName() + " to " + DescribeFactionIdentifier(EnumInt(p.rival))
            + ": paid " + IntToString(moved) + " of " + IntToString(p.points)
            + " -> " + p.turf.GetScoreCard().Describe());
        // after the transfer, so missions don't react to the old score
        let turfsys: ref<TurfSystem> = TurfSystem.GetInstance(GetGameInstance());
        if IsDefined(turfsys) {
            turfsys.SetTurfOwner(p.turf, p.rival);
        }
        TurfAlerts.Warn(TurfAlerts.TurfTitle(p.turf) + " LOST");
    }
}

public class TurfSystem extends ScriptableSystem {
    private let m_player: wref<PlayerPuppet>;
    private let m_turfs: [ref<Turf>];
    private let m_missions: [ref<TurfMission>];
    private let m_killGangerPoints: Int32;
    private let m_lucky: [ref<TurfActEvent>];
    private let m_unlucky: [ref<TurfActEvent>];

    // Lookup index over m_turfs, rebuilt by RebuildIndex() whenever
    // m_turfs is (re)loaded. Slot = subdistrictId, null where no turf.
    private let m_bySubdistrict: [wref<Turf>];

    private persistent let m_saveUID: Int32;

    private let m_dayCallbackId: Uint32;
    private let m_sessionCallbacks: Bool;

    // Turf the player is standing in (null = none / outside all turfs),
    // driven by the PreventionSystem district hook at the bottom.
    private let m_currentTurf: wref<Turf>;
    // Pending dwell timer for m_currentTurf; cancelled on every turf change.
    private let m_visitDelayId: DelayID;
    private let m_visitPending: Bool;
    // World-tick tunables; defaults until Initialize() reads the config.
    private let m_cfg: ref<TurfSimConfig>;
    // Config "neighbors": pairs of turf names, each pair written once.
    private let m_neighborPairs: ref<JsonList>;

    // Bumped on every change a UI could show. UIs compare it with the value
    // they last drew and skip the redraw when equal.
    private let m_version: Int32;

    // Kill batching: a kill only counts into m_pendingKills (slot =
    // FactionIdentifier) and one 0 s callback applies them all, so a burst
    // of kills in one frame costs one score/mission pass.
    private let m_pendingKills: [Int32];
    private let m_pendingKillTurf: wref<Turf>;
    private let m_killFlushId: DelayID;
    private let m_killFlushScheduled: Bool;

    public static func GetInstance(gameInstance: GameInstance) -> ref<TurfSystem> {
        let container: ref<ScriptableSystemsContainer> = GameInstance.GetScriptableSystemsContainer(gameInstance);
        if !IsDefined(container) {
            return null;
        }
        let system: ref<TurfSystem> = container.Get(n"sr5.TurfSystem") as TurfSystem;
        if IsDefined(system) {
            return system;
        } else {
            return null;
        }
    }

    // Session/Ready can fire before we know whether this save has a gang, so
    // listen from the start; Sleep() stops it.
    public func OnAttach() {
        if !IsDefined(this.m_cfg) {
            this.m_cfg = TurfSimConfig.FromJson(null);
        }
        this.ResetKillBatch();
        this.RegisterSessionCallbacks();
    }

    public func OnDetach() {
        // a session change drops the pending callback with it
        this.ResetKillBatch();
        for mission in this.m_missions {
            mission.StopListening();
        }
        this.UnregisterDayUpdateCallback();
        this.UnregisterSessionCallbacks();
    }

    private final func RegisterSessionCallbacks() {
        if !this.m_sessionCallbacks {
            GameInstance.GetCallbackSystem().RegisterCallback(n"Session/Ready", this, n"OnSessionReady");
            GameInstance.GetCallbackSystem().RegisterCallback(n"Session/BeforeSave", this, n"OnBeforeSave");
            this.m_sessionCallbacks = true;
        }
    }

    private final func UnregisterSessionCallbacks() {
        if this.m_sessionCallbacks {
            GameInstance.GetCallbackSystem().UnregisterCallback(n"Session/Ready", this, n"OnSessionReady");
            GameInstance.GetCallbackSystem().UnregisterCallback(n"Session/BeforeSave", this, n"OnBeforeSave");
            this.m_sessionCallbacks = false;
        }
    }

    // No gang in this save: no turf state is read or written. With no turfs
    // loaded, kills and district changes do nothing either. Joining a gang
    // calls Initialize() again, which wakes it.
    private final func Sleep() {
        this.UnregisterSessionCallbacks();
        this.ResetVanillaGangs();
    }

    // A save with a gang loaded earlier in this game process may have left
    // its gang lists in TweakDB: put the vanilla (empty) ones back for every
    // configured turf. Load path only.
    private final func ResetVanillaGangs() {
        let turfs: ref<JsonMap> = ModStorage.Open("sr5").ReadJson("turf_config.json").AsMap().Map("turfs");
        if !IsDefined(turfs) {
            return;
        }
        for name in turfs.KeyList() {
            let turfCfg: ref<JsonMap> = turfs.Map(name);
            if IsDefined(turfCfg) && turfCfg.Contains("subdistrictId") {
                VanillaGangSync.Clear(VanillaGangSync.RecordFor(turfCfg.Int("subdistrictId", -1)));
            }
        }
    }

    public func Initialize(gameInstance: GameInstance) {
        if Equals(this.GetPlayerFaction(), FactionIdentifier.Loner) {
            this.Sleep();
            return;
        }
        this.RegisterSessionCallbacks();
        this.m_player = GetPlayer(gameInstance);

        let store: ref<ModStorage> = 
            ModStorage.Open("sr5");
        let cfgRoot: ref<JsonMap> = 
            store.ReadJson("turf_config.json").AsMap();
    
        this.m_cfg = TurfSimConfig.FromJson(cfgRoot);
        this.m_killGangerPoints = cfgRoot.Int("killGangerPoints", 2);
        this.m_neighborPairs = cfgRoot.List("neighbors");
        this.TraceConfig();

        // Build initial turf state
        if !this.IsStarted() {
            let turfs: ref<JsonMap> =
                cfgRoot.Map("turfs");
            for turf in turfs.KeyList() {
                ArrayPush(this.m_turfs, Turf.Deserialize(turfs.Map(turf), turf));
            }
            this.RebuildIndex();
        }
        // Also covers turfs OnSessionReady loaded before the config was read.
        this.BuildNeighbors();
        this.RecomputeAllChallengers();
        this.Bump();
        this.TraceSnapshot("after Initialize");

        this.LoadMissions(cfgRoot.Map("turfs"));

        this.RegisterDayUpdateCallback();
        this.SyncCurrentTurf();
    }

    public final func GetTurfs() -> [ref<Turf>] {
        return this.m_turfs;
    }

    public final func GetTurfBySubdistrict(subdistrictId: Int32) -> wref<Turf> {
        if subdistrictId < 0 || subdistrictId >= ArraySize(this.m_bySubdistrict) {
            return null;
        }
        return this.m_bySubdistrict[subdistrictId];
    }

    public final func IsPlayerTurf(turf: wref<Turf>) -> Bool {
        return IsDefined(turf) && Equals(turf.GetOwner(), this.GetPlayerFaction());
    }

    // The only definition of contested: a turf is contested when this is not
    // Loner. Cached per turf, so safe on per-frame paths.
    public final func GetChallenger(turf: wref<Turf>) -> FactionIdentifier {
        if !IsDefined(turf) {
            return FactionIdentifier.Loner;
        }
        return turf.GetChallenger();
    }

    public final func IsContested(turf: wref<Turf>) -> Bool {
        return NotEquals(this.GetChallenger(turf), FactionIdentifier.Loner);
    }

    public final func IsPlayerChallenger(turf: wref<Turf>) -> Bool {
        let faction: FactionIdentifier = this.GetPlayerFaction();
        return NotEquals(faction, FactionIdentifier.Loner) && Equals(this.GetChallenger(turf), faction);
    }

    public final func GetVersion() -> Int32 {
        return this.m_version;
    }

    public final func GetSimConfig() -> ref<TurfSimConfig> {
        return this.m_cfg;
    }

    // Game day number; turf state phases are timed in these.
    public final func Today() -> Int32 {
        return GameTime.Days(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
    }

    // After a score or owner change inside the daily tick or a state:
    // the cached challenger and the vanilla gang list, nothing else.
    public final func RecomputeTurf(turf: wref<Turf>) {
        if IsDefined(turf) && turf.RecomputeChallenger(this.m_cfg.contestMargin) {
            this.SyncVanillaGangs(turf);
        }
    }

    // A Flashpoint was won. During an active contest with the player's gang
    // as challenger it counts as flashpointWins days (by default enough to
    // win); otherwise the turf changes hands at once.
    public final func OnFlashpointWon(turf: wref<Turf>) {
        if !IsDefined(turf) {
            return;
        }
        let player: FactionIdentifier = this.GetPlayerFaction();
        let contest: wref<ContestState> = turf.GetContest();
        if IsDefined(contest) && contest.IsPhase(TurfStatePhase.Active)
            && Equals(contest.GetChallenger(), player) {
            Sr5Trace("Flashpoint won in " + turf.GetName() + ": counts toward the active contest");
            if !contest.AddFlashpointWin(turf, this) {
                this.RefreshTurf(turf);
                this.Bump();
            }
            return;
        }
        Sr5Trace("Flashpoint won in " + turf.GetName() + ": no active contest, turf changes hands");
        this.SetTurfOwner(turf, player);
    }

    private final func Bump() {
        this.m_version += 1;
    }

    // After a turf's score or owner changed: the cached challenger first,
    // since missions read it. Does not bump the version; callers do, once.
    private final func RefreshTurf(turf: wref<Turf>) {
        if !IsDefined(turf) {
            return;
        }
        // the vanilla list shows owner + challenger: rewrite only on a change
        if turf.RecomputeChallenger(this.m_cfg.contestMargin) {
            this.SyncVanillaGangs(turf);
        }
        this.EvaluateMissions(turf);
    }

    // Init and load only: O(turfs × gangs). Also rewrites every vanilla gang
    // list, since runtime TweakDB edits aren't saved.
    private final func RecomputeAllChallengers() {
        for turf in this.m_turfs {
            turf.RecomputeChallenger(this.m_cfg.contestMargin);
            this.SyncVanillaGangs(turf);
        }
    }

    private final func SyncVanillaGangs(turf: wref<Turf>) {
        VanillaGangSync.Write(turf.GetDistrictRecord(), turf.GetOwner(), turf.GetChallenger());
    }

    // 0 if the turf has no scores.
    public final func GetPlayerScore(turf: wref<Turf>) -> Int32 {
        if !IsDefined(turf) || !IsDefined(turf.GetScoreCard()) {
            return 0;
        }
        return turf.GetScoreCard().GetScore(this.GetPlayerFaction());
    }

    // Every owner change goes through here so missions can react to it.
    public final func SetTurfOwner(turf: wref<Turf>, faction: FactionIdentifier) {
        if !IsDefined(turf) || Equals(turf.GetOwner(), faction) {
            return;
        }
        let wasMine: Bool = this.IsPlayerTurf(turf);
        Sr5Trace("Owner " + turf.GetName() + ": " + DescribeFactionIdentifier(EnumInt(turf.GetOwner()))
            + " -> " + DescribeFactionIdentifier(EnumInt(faction)));
        turf.SetOwner(faction);
        // the challenger is relative to the owner; missions below read it
        turf.RecomputeChallenger(this.m_cfg.contestMargin);
        this.SyncVanillaGangs(turf);
        this.UpdateRank(turf);
        if wasMine {
            for mission in turf.GetMissions() {
                mission.OnTurfLost(turf);
            }
        }
        this.EvaluateMissions(turf);
        this.Bump();
    }

    // sr5_rank counts turfs captured for the first time since joining the gang;
    // sr5_held_<subdistrict> remembers which. Its home turfs never count.
    private final func UpdateRank(turf: wref<Turf>) {
        if !this.IsPlayerTurf(turf) || Equals(turf.GetHomeGang(), this.GetPlayerFaction()) {
            return;
        }
        let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(this.GetGameInstance());
        let heldFact: CName = this.HeldFact(turf);
        if quests.GetFact(heldFact) == 0 {
            quests.SetFact(heldFact, 1);
            quests.SetFact(n"sr5_rank", quests.GetFact(n"sr5_rank") + 1);
            this.Bump();
        }
    }

    private final func HeldFact(turf: wref<Turf>) -> CName {
        return StringToName("sr5_held_" + IntToString(turf.GetSubdistrict()));
    }

    public final func HasActiveMission() -> Bool {
        for mission in this.m_missions {
            if mission.IsActive() {
                return true;
            }
        }
        return false;
    }

    // The old gang keeps its turfs, scores and _done facts stay, rank starts
    // over. sr5_switched is for the quest graph, which sets it back to 0.
    public final func SwitchGang(faction: FactionIdentifier) {
        let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(this.GetGameInstance());
        let lost: array<wref<Turf>>;
        for turf in this.m_turfs {
            if this.IsPlayerTurf(turf) {
                ArrayPush(lost, turf);
            }
            quests.SetFact(this.HeldFact(turf), 0);
            turf.ResetDecayCarry();
        }
        quests.SetFact(n"sr5_rank", 0);
        quests.SetFact(n"sr5_faction", EnumInt(faction));

        for lostTurf in lost {
            for lostMission in lostTurf.GetMissions() {
                lostMission.OnTurfLost(lostTurf);
            }
        }
        for each in this.m_turfs {
            for mission in each.GetMissions() {
                mission.OnGangSwitched(each);
            }
            this.EvaluateMissions(each);
        }
        quests.SetFact(n"sr5_switched", 1);
        this.Bump();
    }

    // Call after a turf's score or owner changed. Only touches its missions.
    public final func EvaluateMissions(turf: wref<Turf>) {
        if !IsDefined(turf) || !this.IsStarted() {
            return;
        }
        for mission in turf.GetMissions() {
            mission.Evaluate(turf);
        }
    }

    // Without `against`, or when it resolves to Loner or the player's own
    // gang, the score goes through the proportional rebalance. With it, the
    // points move between the player's gang and that gang only: a win takes
    // up to `delta` from it (less if it has fewer), a loss gives it up to
    // -delta, never taking the player below the turf's floor.
    public final func ApplyMissionScore(subdistrictId: Int32, delta: Int32, opt against: ref<MissionOpponent>) {
        let turf: wref<Turf> = this.GetTurfBySubdistrict(subdistrictId);
        if !IsDefined(turf) || !IsDefined(turf.GetScoreCard()) {
            return;
        }
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        let vars: TurfAlgoVars = turf.GetVariables();
        let player: FactionIdentifier = this.GetPlayerFaction();
        let opponent: FactionIdentifier = FactionIdentifier.Loner;
        if IsDefined(against) {
            opponent = against.Resolve(turf, this);
        }

        Sr5Trace("Mission score " + turf.GetName() + ": " + IntToString(delta)
            + (NotEquals(opponent, FactionIdentifier.Loner) ? " against " + DescribeFactionIdentifier(EnumInt(opponent)) : " (rebalance)"));
        if NotEquals(opponent, FactionIdentifier.Loner) && NotEquals(opponent, player) {
            if delta > 0 {
                // nothing to take from them: fall back to the rebalance so
                // the win still counts
                if card.Transfer(opponent, player, delta) == 0 {
                    card.AdjustScore(player, delta, vars.floor);
                }
            } else {
                card.Transfer(player, opponent, -delta, vars.floor);
            }
        } else {
            card.AdjustScore(player, delta, vars.floor);
        }
        this.RefreshTurf(turf);
        this.Bump();
        Sr5Trace("  -> " + turf.Snapshot());
    }

    // Safe to call any time: does nothing until SR5 is started and both the
    // turfs and the missions are loaded (their order differs on load).
    public final func SyncMissions() {
        this.LinkMissions();
        if !this.IsStarted() || ArraySize(this.m_turfs) == 0 {
            return;
        }
        for mission in this.m_missions {
            let turf: wref<Turf> = this.GetTurfBySubdistrict(mission.GetSubdistrict());
            if IsDefined(turf) {
                mission.Sync(turf);
            } else {
                RedLog.AppendLevel("sr5", "ERROR", "Mission " + mission.GetId()
                    + " has no loaded turf in subdistrict " + IntToString(mission.GetSubdistrict()));
            }
        }
    }

    private final func LinkMissions() {
        for turf in this.m_turfs {
            turf.ClearMissions();
        }
        for mission in this.m_missions {
            let turf: wref<Turf> = this.GetTurfBySubdistrict(mission.GetSubdistrict());
            if IsDefined(turf) {
                turf.LinkMission(mission);
            }
        }
    }

    // Always from the config, never from turf_state, so missions added later
    // reach existing saves.
    private final func LoadMissions(turfs: ref<JsonMap>) {
        for old in this.m_missions {
            old.StopListening();
        }
        ArrayClear(this.m_missions);
        if !IsDefined(turfs) {
            return;
        }
        for name in turfs.KeyList() {
            let turfCfg: ref<JsonMap> = turfs.Map(name);
            if IsDefined(turfCfg) && turfCfg.Contains("missions") {
                // -1 matches no turf; 0 is a real subdistrict (Arasaka Waterfront)
                let subdistrict: Int32 = turfCfg.Int("subdistrictId", -1);
                let list: ref<JsonList> = turfCfg.List("missions");
                let i: Int32 = 0;
                while IsDefined(list) && i < list.Size() {
                    this.AddMission(TurfMission.Deserialize(list.MapAt(i), subdistrict, this), name);
                    i += 1;
                }
            }
        }
    }

    private final func AddMission(mission: ref<TurfMission>, turfName: String) {
        if !IsDefined(mission) {
            RedLog.AppendLevel("sr5", "ERROR", "Mission without an id, or with a bad class, in turf " + turfName);
            return;
        }
        for other in this.m_missions {
            if Equals(other.GetId(), mission.GetId()) {
                RedLog.AppendLevel("sr5", "ERROR", "Duplicate mission id " + mission.GetId() + " in turf " + turfName);
                return;
            }
        }
        ArrayPush(this.m_missions, mission);
        mission.StartListening();
    }

    public final func GetCurrentTurf() -> wref<Turf> {
        return this.m_currentTurf;
    }

    // Real seconds the player must stay inside one turf before it counts
    // as visited, so driving through doesn't reset decay.
    public static func VisitDwellSeconds() -> Float {
        return 180.0;
    }

    // Called with the district on top of PreventionSystem's stack. That can
    // be a sub-area, so walk up the parents until one is a configured turf.
    public final func OnPlayerDistrictChanged(district: wref<District>) {
        let next: wref<Turf> = null;
        if IsDefined(district) {
            let rec: wref<District_Record> = district.GetDistrictRecord();
            while IsDefined(rec) && !IsDefined(next) {
                next = this.GetTurfBySubdistrict(EnumInt(rec.Type()));
                rec = rec.ParentDistrict();
            }
        }

        // Nested district areas inside the same turf fire too; don't let
        // those restart the timer.
        if next == this.m_currentTurf {
            return;
        }
        // kills so far count for the turf they happened in
        this.FlushKills();
        this.m_currentTurf = next;

        // Leaving (or switching turf) voids the pending visit: the player has
        // to stay continuously for the whole dwell window.
        this.CancelVisitTimer();
        if IsDefined(next) {
            let cb: ref<Sr5TurfVisitCallback> = new Sr5TurfVisitCallback();
            cb.system = this;
            cb.turf = next;
            this.m_visitDelayId = GameInstance.GetDelaySystem(this.GetGameInstance())
                .DelayCallback(cb, TurfSystem.VisitDwellSeconds());
            this.m_visitPending = true;
        }
    }

    public final func OnVisitTimerElapsed(turf: wref<Turf>) {
        this.m_visitPending = false;
        // Belt and braces: the cancel should already cover a turf change.
        if IsDefined(turf) && turf == this.m_currentTurf {
            turf.MarkVisited();
        }
    }

    // When the player kills a ganger, that counts! O(1): the kill is only
    // counted here; FlushKills() applies the whole batch next frame.
    public final func OnPlayerKill(turf: wref<Turf>, killedGang: FactionIdentifier) {
        if !IsDefined(turf) {
            return;
        }
        // one batch = one turf
        if this.m_killFlushScheduled && turf != this.m_pendingKillTurf {
            this.FlushKills();
        }
        let i: Int32 = EnumInt(killedGang);
        if i >= ArraySize(this.m_pendingKills) {
            ArrayResize(this.m_pendingKills, i + 1);
        }
        this.m_pendingKills[i] += 1;
        this.m_pendingKillTurf = turf;

        if !this.m_killFlushScheduled {
            let cb: ref<Sr5KillFlushCallback> = new Sr5KillFlushCallback();
            cb.system = this;
            this.m_killFlushId = GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(cb, 0.0);
            this.m_killFlushScheduled = true;
        }
    }

    public final func OnKillFlushTimer() {
        // already fired: nothing to cancel
        this.m_killFlushScheduled = false;
        this.FlushKills();
    }

    // One AdjustScore per gang that lost members, then one challenger
    // recompute, one mission pass and one version bump. O(gangs).
    private final func FlushKills() {
        if this.m_killFlushScheduled {
            GameInstance.GetDelaySystem(this.GetGameInstance()).CancelCallback(this.m_killFlushId);
            this.m_killFlushScheduled = false;
        }
        let turf: wref<Turf> = this.m_pendingKillTurf;
        this.m_pendingKillTurf = null;
        if !IsDefined(turf) || !IsDefined(turf.GetScoreCard()) {
            this.ClearPendingKills();
            return;
        }
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        let vars: TurfAlgoVars = turf.GetVariables();
        let i: Int32 = 0;
        while i < ArraySize(this.m_pendingKills) {
            let kills: Int32 = this.m_pendingKills[i];
            if kills > 0 {
                card.AdjustScore(MakeFactionIdentifier(i), -kills * this.m_killGangerPoints, vars.floor);
                Sr5Trace("Kills " + turf.GetName() + ": " + DescribeFactionIdentifier(i) + " x" + IntToString(kills));
                this.m_pendingKills[i] = 0;
            }
            i += 1;
        }
        this.RefreshTurf(turf);
        this.Bump();
        Sr5Trace("  -> " + turf.Snapshot());
    }

    private final func ClearPendingKills() {
        let i: Int32 = 0;
        while i < ArraySize(this.m_pendingKills) {
            this.m_pendingKills[i] = 0;
            i += 1;
        }
    }

    // Drops a batch whose callback can no longer fire (session change) or
    // whose turf objects are being replaced (load).
    private final func ResetKillBatch() {
        this.m_killFlushScheduled = false;
        this.m_pendingKillTurf = null;
        ArrayResize(this.m_pendingKills, EnumInt(FactionIdentifier.Aldecaldos) + 1);
        this.ClearPendingKills();
    }

    private final func CancelVisitTimer() {
        if this.m_visitPending {
            GameInstance.GetDelaySystem(this.GetGameInstance()).CancelCallback(this.m_visitDelayId);
            this.m_visitPending = false;
        }
    }

    private final func SyncCurrentTurf() {
        let prevention: ref<PreventionSystem> = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance())
            .Get(n"PreventionSystem") as PreventionSystem;
        if IsDefined(prevention) {
            this.OnPlayerDistrictChanged(prevention.GetCurrentDistrict());
        }
    }

    private final func RebuildIndex() {
        let maxId: Int32 = -1;
        for turf in this.m_turfs {
            if turf.GetSubdistrict() > maxId {
                maxId = turf.GetSubdistrict();
            }
        }

        ArrayClear(this.m_bySubdistrict);
        ArrayResize(this.m_bySubdistrict, maxId + 1);

        for turf in this.m_turfs {
            this.m_bySubdistrict[turf.GetSubdistrict()] = turf;
            turf.SetDistrictRecord(VanillaGangSync.RecordFor(turf.GetSubdistrict()));
        }
    }

    // Fills each turf's neighbours from the config pairs, both directions.
    // Init and load only: O(pairs x turfs).
    private final func BuildNeighbors() {
        for turf in this.m_turfs {
            turf.ClearNeighbors();
        }
        let i: Int32 = 0;
        while IsDefined(this.m_neighborPairs) && i < this.m_neighborPairs.Size() {
            let pair: ref<JsonList> = this.m_neighborPairs.ListAt(i);
            let a: wref<Turf> = IsDefined(pair) ? this.GetTurfByName(pair.TextAt(0, "")) : null;
            let b: wref<Turf> = IsDefined(pair) ? this.GetTurfByName(pair.TextAt(1, "")) : null;
            if IsDefined(a) && IsDefined(b) && a != b {
                a.AddNeighbor(b);
                b.AddNeighbor(a);
            } else {
                RedLog.AppendLevel("sr5", "ERROR", "Bad neighbors entry " + IntToString(i)
                    + " in turf_config.json: need two different turf names");
            }
            i += 1;
        }
        for turf in this.m_turfs {
            let names: String = "";
            for n in turf.GetNeighbors() {
                names += (StrLen(names) > 0 ? ", " : "") + n.GetName();
            }
            Sr5Trace("Neighbors " + turf.GetName() + ": " + (StrLen(names) > 0 ? names : "none"));
        }
    }

    // Linear; init and load only.
    private final func GetTurfByName(name: String) -> wref<Turf> {
        for turf in this.m_turfs {
            if Equals(turf.GetName(), name) {
                return turf;
            }
        }
        return null;
    }

    // Same fact SenorCincoCore sets once SR5 is readied.
    private final func IsStarted() -> Bool {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(n"sr5_started") != 0;
    }

    public final func GetPlayerFaction() -> FactionIdentifier {
        return MakeFactionIdentifier(GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(n"sr5_faction"));
    }

    private final func RegisterDayUpdateCallback() {
        let evt: ref<DayPassedEvent> = new DayPassedEvent();
        let timeout: GameTime = GameTime.MakeGameTime(0, 24, 0, 0);
        let entryTime: GameTime = GameTime.MakeGameTime(0, 24, 0, 0);
        this.m_dayCallbackId = GameInstance
            .GetTimeSystem(this.m_player.GetGame())
            .RegisterIntervalListener(this.m_player, evt, entryTime, timeout, -1);
    }

    private final func UnregisterDayUpdateCallback() {
        if this.m_dayCallbackId > 0u {
            GameInstance
            .GetTimeSystem(this.m_player.GetGame())
            .UnregisterListener(this.m_dayCallbackId);
        }
    }

    // Chance a contest day on the player's turf goes to the challenger:
    // lossChanceCap at the floor, falling exponentially to ~0.1% of it at
    // score 100 (when chaosCoeff is 1). Lower chaos hugs the floor.
    public final func LossChance(score: Int32, vars: TurfAlgoVars) -> Float {
        let span: Float = Cast<Float>(Max(100 - vars.floor, 1));
        let d: Float = ClampF(Cast<Float>(score - vars.floor) / span, 0.0, 1.0);
        return this.m_cfg.lossChanceCap * ExpF(-6.856 * d / MaxF(vars.chaosCoefficient, 0.05));
    }

    private final func RollDailyEvent(turf: ref<Turf>, faction: FactionIdentifier) {
        let roll: Int32 = RandRange(1, 101);
        let pool: array<ref<TurfActEvent>>;
        if roll == 1 {
            pool = this.m_unlucky;
        } else {
            if roll == 100 {
                pool = this.m_lucky;
            }
        }
        if ArraySize(pool) > 0 {
            pool[RandRange(0, ArraySize(pool))].Execute(TurfPayload.Create(turf, faction));
        }
    }

    // The world tick, once per game day. Loops all turfs (16), which is the
    // one place that may; everything here is O(turfs x gangs) or less.
    //   1. decay of the player's gang on neglected turfs
    //   2. turf states advance (pending -> active -> recovering -> gone)
    //   3. expansions, withdrawals and contests open (pending)
    //   4. contest rolls
    public final func OnDayPassed(evt: ref<DayPassedEvent>) -> Void {
        if ArraySize(this.m_turfs) == 0 {
            return;
        }
        Sr5Trace("===== Day " + IntToString(this.Today()) + " =====");
        // kills from before midnight count before the day's rules run
        this.FlushKills();
        let player: FactionIdentifier = this.GetPlayerFaction();

        for turf in this.m_turfs {
            this.DecayTurf(turf, player);
        }
        for turf in this.m_turfs {
            turf.AdvanceStates(this);
        }
        for turf in this.m_turfs {
            this.TryOpenExpansion(turf, player);
            this.TryOpenWithdrawal(turf, player);
        }
        for turf in this.m_turfs {
            this.TryOpenContest(turf);
        }
        for turf in this.m_turfs {
            let contest: wref<ContestState> = turf.GetContest();
            if IsDefined(contest) {
                contest.RollDay(turf, this);
            }
        }

        for turf in this.m_turfs {
            if this.IsPlayerTurf(turf) {
                this.RollDailyEvent(turf, player);
            }
            // missions see the day's final state
            this.RefreshTurf(turf);
        }
        this.Bump();
        this.TraceSnapshot("end of day " + IntToString(this.Today()));
    }

    // Every turf on one line each; a broken scorecard invariant also goes
    // to ERROR. Daily, init and load only.
    private final func TraceSnapshot(reason: String) {
        Sr5Trace("--- Turfs " + reason + " ---");
        for turf in this.m_turfs {
            let line: String = turf.Snapshot();
            Sr5Trace(line);
            if StrContains(line, "!!") {
                RedLog.AppendLevel("sr5", "ERROR", "Scorecard invariant broken: " + line);
            }
        }
    }

    // What was actually parsed, to catch a key that silently fell back.
    private final func TraceConfig() {
        let c: ref<TurfSimConfig> = this.m_cfg;
        Sr5Trace("Config: decay " + FloatToStringPrec(c.decayRatePerDay, 2) + "/day, grace "
            + IntToString(c.graceDays) + "d, loss cap " + FloatToStringPrec(c.lossChanceCap, 2)
            + ", margin " + IntToString(c.contestMargin) + ", wins needed " + IntToString(c.contestWinsNeeded)
            + ", flashpoint wins " + IntToString(c.flashpointWins) + ", bonus " + IntToString(c.winBonusMin)
            + "-" + IntToString(c.winBonusMax) + ", expand at " + IntToString(c.expandAt) + " (chaos "
            + FloatToStringPrec(c.expansionChaos, 3) + "), entry " + IntToString(c.entryMin) + "-"
            + IntToString(c.entryMax) + ", max gangs " + IntToString(c.maxGangs) + ", withdraw below "
            + IntToString(c.withdrawBelow) + ", kill points " + IntToString(this.m_killGangerPoints));
        let k: Int32 = 0;
        while k < EnumInt(TurfStateKind.Count) {
            let kind: TurfStateKind = IntEnum<TurfStateKind>(k);
            let len: ref<TurfPhaseLengths> = c.Phases(kind);
            Sr5Trace("Config phases " + TurfState.KindKey(kind) + ": pending " + IntToString(len.pending)
                + "d, recovering " + IntToString(len.recovering) + "d");
            k += 1;
        }
        Sr5Trace("Config neighbors: " + IntToString(IsDefined(this.m_neighborPairs) ? this.m_neighborPairs.Size() : 0) + " pairs");
    }

    // Only where the player's gang is on the scorecard, after the grace
    // period. Fractions carry over, so slow decay still adds up.
    private final func DecayTurf(turf: wref<Turf>, player: FactionIdentifier) {
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        if !IsDefined(card) || !card.Has(player) || !turf.NotVisitedFor(this.m_cfg.graceDays) {
            return;
        }
        let vars: TurfAlgoVars = turf.GetVariables();
        let whole: Int32 = turf.TakeDecay(this.m_cfg.decayRatePerDay * vars.decayCoefficient);
        if whole > 0 {
            let after: Int32 = card.AdjustScore(player, -whole, vars.floor);
            this.RecomputeTurf(turf);
            Sr5Trace("Decay " + turf.GetName() + ": -"
                + IntToString(whole) + " -> " + IntToString(after));
        }
    }

    // An NPC owner at expandAt or more (or, below that, by a chance scaled
    // by this turf's chaosCoeff) moves into one random neighbour it isn't in
    // yet, if that neighbour has room and no expansion underway.
    private final func TryOpenExpansion(turf: wref<Turf>, player: FactionIdentifier) {
        let owner: FactionIdentifier = turf.GetOwner();
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        if !IsDefined(card) || Equals(owner, FactionIdentifier.Loner) || Equals(owner, player) {
            return;
        }
        let byRule: Bool = card.GetScore(owner) >= this.m_cfg.expandAt;
        if !byRule && RandF() >= this.m_cfg.expansionChaos * turf.GetVariables().chaosCoefficient {
            return;
        }
        let candidates: array<wref<Turf>>;
        for n in turf.GetNeighbors() {
            let ncard: wref<FactionScoreCard> = n.GetScoreCard();
            if IsDefined(ncard) && !IsDefined(n.GetState(TurfStateKind.Expansion))
                && !ncard.Has(owner) && ncard.CountActive() < this.m_cfg.maxGangs {
                ArrayPush(candidates, n);
            }
        }
        let reason: String = byRule ? "at " + IntToString(card.GetScore(owner)) : "by chance";
        if ArraySize(candidates) > 0 {
            let target: wref<Turf> = candidates[RandRange(0, ArraySize(candidates))];
            Sr5Trace("Expansion " + DescribeFactionIdentifier(EnumInt(owner)) + " from " + turf.GetName()
                + " (" + reason + "): " + IntToString(ArraySize(candidates)) + " of "
                + IntToString(ArraySize(turf.GetNeighbors())) + " neighbours open, picked " + target.GetName());
            target.StartState(ExpansionState.Create(owner, turf.GetName()), this);
        } else {
            Sr5Trace("Expansion " + DescribeFactionIdentifier(EnumInt(owner)) + " from " + turf.GetName()
                + " (" + reason + "): no neighbour open of " + IntToString(ArraySize(turf.GetNeighbors())));
        }
    }

    // One withdrawal at a time per turf: the first NPC gang below
    // withdrawBelow that doesn't own the turf.
    private final func TryOpenWithdrawal(turf: wref<Turf>, player: FactionIdentifier) {
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        if !IsDefined(card) || IsDefined(turf.GetState(TurfStateKind.Withdrawal)) {
            return;
        }
        let i: Int32 = 1;
        while i <= EnumInt(FactionIdentifier.Aldecaldos) {
            let gang: FactionIdentifier = MakeFactionIdentifier(i);
            if NotEquals(gang, FactionIdentifier.Loner) && NotEquals(gang, player)
                && NotEquals(gang, turf.GetOwner()) && card.Has(gang)
                && card.GetScore(gang) < this.m_cfg.withdrawBelow {
                turf.StartState(WithdrawalState.Create(gang), this);
                return;
            }
            i += 1;
        }
    }

    // A contested turf with no contest (a recovering one still holds the
    // slot, which is what keeps a new one from opening right away).
    private final func TryOpenContest(turf: wref<Turf>) {
        if this.IsContested(turf) && !IsDefined(turf.GetState(TurfStateKind.Contest)) && !turf.BlocksContest() {
            turf.StartState(ContestState.Create(turf.GetOwner(), turf.GetChallenger()), this);
        }
    }

    protected cb func OnSessionReady(event: ref<GameSessionEvent>) {
        if !this.IsStarted() {
            return;
        }

        let restoredUID: Int32 = this.m_saveUID;
        if restoredUID == 0 {
            return;
        }

        let store: ref<ModStorage> = 
            ModStorage.Open("sr5");
        let cfgRoot: ref<JsonMap> = 
            store.ReadJson("turf_state_" + IntToString(restoredUID) + ".json").AsMap();
        let turfs: ref<JsonMap> =
            cfgRoot.Map("turfs");
        // kills counted against the old turf objects
        this.ResetKillBatch();
        for turf in turfs.KeyList() {
            ArrayPush(this.m_turfs, Turf.Deserialize(turfs.Map(turf), turf));
        }
        this.RebuildIndex();
        this.BuildNeighbors();
        // Before SyncMissions: missions read the challenger. If Initialize()
        // hasn't read the config yet, it recomputes these again.
        this.RecomputeAllChallengers();
        // Turf objects were just replaced; re-resolve where the player is.
        this.SyncCurrentTurf();
        this.SyncMissions();
        this.Bump();
        this.TraceSnapshot("after load");

        let service: ref<SenorCincoUIDService> = SenorCincoUIDService.GetInstance();
        if IsDefined(service) {
            RedLog.AppendLevel("sr5", "DEBUG", "OnSessionReady - Previous, Current m_saveUID: "
                + IntToString(this.m_saveUID) + ", "
                + IntToString(service.PeekNextUID()));

            this.m_saveUID = service.MintUID();
        }
    }

    protected cb func OnBeforeSave(event: ref<GameSessionEvent>) {
        if !this.IsStarted() {
            return;
        }

        if this.m_saveUID == 0 {
            let service: ref<SenorCincoUIDService> = SenorCincoUIDService.GetInstance();
            if IsDefined(service) {
                RedLog.AppendLevel("sr5", "DEBUG", "OnBeforeSave - Previous, Current m_saveUID: "
                    + IntToString(this.m_saveUID) + ", "
                    + IntToString(service.PeekNextUID()));

                this.m_saveUID = service.MintUID();
            }
        }

        let root: ref<JsonMap> = JsonMap.Make();
        let turfs: ref<JsonMap> = JsonMap.Make();
        for turf in this.m_turfs {
            turfs.Put(turf.GetName(), Turf.Serialize(turf));
        }
        root.Put("turfs", turfs);

        let store: ref<ModStorage> = 
            ModStorage.Open("sr5");
        store.WriteJson("turf_state_" + IntToString(this.m_saveUID) + ".json", root);
    }
}

public class Sr5TurfVisitCallback extends DelayCallback {
    public let system: wref<TurfSystem>;
    public let turf: wref<Turf>;

    public func Call() -> Void {
        if IsDefined(this.system) {
            this.system.OnVisitTimerElapsed(this.turf);
        }
    }
}

public class Sr5KillFlushCallback extends DelayCallback {
    public let system: wref<TurfSystem>;

    public func Call() -> Void {
        if IsDefined(this.system) {
            this.system.OnKillFlushTimer();
        }
    }
}

// Fires on district enter AND exit; after wrappedMethod the district stack
// is updated, so GetCurrentDistrict() is where the player is now.
@wrapMethod(PreventionSystem)
private final func OnDistrictAreaEntered(request: ref<DistrictEnteredEvent>) {
    wrappedMethod(request);
    let turfsys: ref<TurfSystem> = TurfSystem.GetInstance(this.GetGameInstance());
    if IsDefined(turfsys) {
        turfsys.OnPlayerDistrictChanged(this.GetCurrentDistrict());
    }
}

// TurfSystem registers its daily interval listener on the player
// (time system listeners must be entities); hand the event back.
@addMethod(PlayerPuppet)
protected cb func OnSr5DayPassed(evt: ref<DayPassedEvent>) -> Bool {
    let turfsys: ref<TurfSystem> = TurfSystem.GetInstance(this.GetGame());
    if IsDefined(turfsys) {
        turfsys.OnDayPassed(evt);
    }
    return false;
}

@addField(ScriptedPuppet)
private let m_sr5_kill_counted: Bool;

@wrapMethod(ScriptedPuppet)
protected func RewardKiller(killer: wref<GameObject>, killType: gameKillType, isAnyDamageNonlethal: Bool) -> Void {
    wrappedMethod(killer, killType, isAnyDamageNonlethal);

    if !this.IsCharacterGanger() { 
        return; 
    }

    let player: wref<PlayerPuppet> = killer as PlayerPuppet;
    if !IsDefined(player) || player.IsReplacer() { 
        return; 
    }

    if NotEquals(killType, gameKillType.Normal) || this.m_killRewardDisabled || this.m_sr5_kill_counted {
        return;
    }
    this.m_sr5_kill_counted = true;

    let turfsys: ref<TurfSystem> = TurfSystem.GetInstance(this.GetGame());
    if !IsDefined(turfsys) { 
        return; 
    }

    let turf: wref<Turf> = turfsys.GetCurrentTurf();
    let record: wref<Character_Record> = TweakDBInterface.GetCharacterRecord(this.GetRecordID());
    if !IsDefined(turf) || !IsDefined(record) || !IsDefined(record.Affiliation()) {
        return;
    }

    let gang: FactionIdentifier = AffiliationToFactionIdentifier(record.Affiliation().Type());
    if Equals(gang, FactionIdentifier.Loner) { 
        return; 
    }

    turfsys.OnPlayerKill(turf, gang);
}