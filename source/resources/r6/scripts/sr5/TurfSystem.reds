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
    }

    public final func NotVisitedFor(days: Int32) -> Bool {
        return this.m_lastvisited < Turf.Now() - days * 86400;
    }

    private static func Now() -> Int32 {
        return GameTime.GetSeconds(GameInstance.GetTimeSystem(GetGameInstance()).GetGameTime());
    }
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

// Hands the turf to its strongest rival, resets our score to a random value
// in [floor, 50], and shows a relic-malfunction style "<TURF> LOST" warning.
public class TurfLossEvent extends TurfActEvent {
    protected func Precondition(opt payload: ref<IPayload>) -> Bool {
        let p: ref<TurfPayload> = payload as TurfPayload;
        return IsDefined(p) && IsDefined(p.turf) && IsDefined(p.turf.GetScoreCard())
            && Equals(p.turf.GetOwner(), p.faction)
            && NotEquals(p.turf.GetScoreCard().GetTopRival(p.faction), FactionIdentifier.Loner);
    }

    protected func ExecuteInternal(opt payload: ref<IPayload>) {
        let p: ref<TurfPayload> = payload as TurfPayload;
        let card: wref<FactionScoreCard> = p.turf.GetScoreCard();
        let rival: FactionIdentifier = card.GetTopRival(p.faction);
        // upper bound is exclusive; a floor above 50 collapses to exactly 50
        card.SetScore(p.faction, RandRange(Min(p.turf.GetVariables().floor, 50), 51));
        // after the score reset, so missions don't react to the old score
        let turfsys: ref<TurfSystem> = TurfSystem.GetInstance(GetGameInstance());
        if IsDefined(turfsys) {
            turfsys.SetTurfOwner(p.turf, rival);
        }

        let msg: SimpleScreenMessage;
        msg.isShown = true;
        msg.duration = 5.0;
        msg.message = StrUpper(StrReplaceAll(p.turf.GetName(), "_", " ")) + " LOST";
        msg.type = SimpleMessageType.Relic;
        GameInstance.GetBlackboardSystem(GetGameInstance())
            .Get(GetAllBlackboardDefs().UI_Notifications)
            .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(msg), true);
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
    private let m_dayDecayRate: Int32;

    // A gang within this many points of the owner (or above) contests it.
    private let m_contestMargin: Int32;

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
    
        this.m_dayDecayRate = cfgRoot.Int("decayRatePerDay", 1);
        this.m_killGangerPoints = cfgRoot.Int("killGangerPoints", 2);
        this.m_contestMargin = cfgRoot.Int("contestMargin", 10);

        // Build initial turf state
        if !this.IsStarted() {
            let turfs: ref<JsonMap> =
                cfgRoot.Map("turfs");
            for turf in turfs.KeyList() {
                ArrayPush(this.m_turfs, Turf.Deserialize(turfs.Map(turf), turf));
            }
            this.RebuildIndex();
        }
        // Also covers turfs OnSessionReady loaded before the margin was read.
        this.RecomputeAllChallengers();
        this.Bump();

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
        if turf.RecomputeChallenger(this.m_contestMargin) {
            this.SyncVanillaGangs(turf);
        }
        this.EvaluateMissions(turf);
    }

    // Init and load only: O(turfs × gangs). Also rewrites every vanilla gang
    // list, since runtime TweakDB edits aren't saved.
    private final func RecomputeAllChallengers() {
        for turf in this.m_turfs {
            turf.RecomputeChallenger(this.m_contestMargin);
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
        turf.SetOwner(faction);
        // the challenger is relative to the owner; missions below read it
        turf.RecomputeChallenger(this.m_contestMargin);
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
                this.m_pendingKills[i] = 0;
            }
            i += 1;
        }
        this.RefreshTurf(turf);
        this.Bump();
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

    // 0.95 at the floor, falling exponentially to ~0.001 at score 100
    // (when chaosCoeff is 1). Lower chaos makes the curve hug the floor.
    private final func LossChance(score: Int32, vars: TurfAlgoVars) -> Float {
        let span: Float = Cast<Float>(Max(100 - vars.floor, 1));
        let d: Float = ClampF(Cast<Float>(score - vars.floor) / span, 0.0, 1.0);
        return 0.95 * ExpF(-6.856 * d / MaxF(vars.chaosCoefficient, 0.05));
    }

    private final func RollTurfLoss(turf: ref<Turf>, score: Int32, faction: FactionIdentifier) {
        if RandF() < this.LossChance(score, turf.GetVariables()) {
            let loss: ref<TurfActEvent> = new TurfLossEvent();
            loss.Execute(TurfPayload.Create(turf, faction));
        }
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

    // Handle Decay Rate and Event Rolls
    public final func OnDayPassed(evt: ref<DayPassedEvent>) -> Void {
        let faction: FactionIdentifier = this.GetPlayerFaction();

        for turf in this.m_turfs {
            // Decay
            if turf.NotVisitedFor(1) {
                let vars: TurfAlgoVars = turf.GetVariables();
                let card: wref<FactionScoreCard> = turf.GetScoreCard();
                let decay: Int32 = 
                    CeilF(Cast<Float>(this.m_dayDecayRate) * vars.decayCoefficient);
                let loss: Int32 = vars.isCoreTurf ? Cast<Int32>(0.1 * Cast<Float>(decay)) : decay;
                let decayed: Int32 = card.AdjustScore(faction, -loss, vars.floor);
                RedLog.AppendLevel("sr5", "DEBUG", "Daily Decay - "
                    + turf.GetName() + " - "
                    + IntToString(decayed));
            }

            // Event Roolls
            if Equals(turf.GetOwner(), faction) {
                this.RollTurfLoss(turf, turf.GetScoreCard().GetScore(faction), faction);
                // a turf lost just now gets no further event today
                if Equals(turf.GetOwner(), faction) {
                    this.RollDailyEvent(turf, faction);
                }
            }

            this.RefreshTurf(turf);
        }
        this.Bump();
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
        // Before SyncMissions: missions read the challenger. If Initialize()
        // hasn't read the margin yet, it recomputes these again.
        this.RecomputeAllChallengers();
        // Turf objects were just replaced; re-resolve where the player is.
        this.SyncCurrentTurf();
        this.SyncMissions();
        this.Bump();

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