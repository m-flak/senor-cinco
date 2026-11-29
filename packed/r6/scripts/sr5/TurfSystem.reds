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
    private let m_district: Int32;
    private let m_subdistrict: Int32;
    private let m_lastvisited: Int32;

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

    public final func GetDistrict() -> Int32 {
        return this.m_district;
    }

    public final func GetSubdistrict() -> Int32 {
        return this.m_subdistrict;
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

public class TurfSystem extends ScriptableSystem {
    private let m_player: wref<PlayerPuppet>;
    private let m_turfs: [ref<Turf>];

    // Lookup index over m_turfs, rebuilt by RebuildIndex() whenever
    // m_turfs is (re)loaded. Slot = subdistrictId, null where no turf.
    private let m_bySubdistrict: [wref<Turf>];

    private persistent let m_saveUID: Int32;

    private let m_dayCallbackId: Uint32;

    // Turf the player is standing in (null = none / outside all turfs),
    // driven by the PreventionSystem district hook at the bottom.
    private let m_currentTurf: wref<Turf>;
    // Pending dwell timer for m_currentTurf; cancelled on every turf change.
    private let m_visitDelayId: DelayID;
    private let m_visitPending: Bool;
    private let m_dayDecayRate: Int32;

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

    public func OnAttach() {
        GameInstance.GetCallbackSystem().RegisterCallback(n"Session/Ready", this, n"OnSessionReady");
        GameInstance.GetCallbackSystem().RegisterCallback(n"Session/BeforeSave", this, n"OnBeforeSave");
    }

    public func OnDetach() {
        this.UnregisterDayUpdateCallback();
    }

    public func Initialize(gameInstance: GameInstance) {
        this.m_player = GetPlayer(gameInstance);
       
        let store: ref<ModStorage> = 
            ModStorage.Open("sr5");
        let cfgRoot: ref<JsonMap> = 
            store.ReadJson("turf_config.json").AsMap();
    
        this.m_dayDecayRate = cfgRoot.Int("decayRatePerDay", 1);

        // Build initial turf state
        if !this.IsStarted() {
            let turfs: ref<JsonMap> =
                cfgRoot.Map("turfs");
            for turf in turfs.KeyList() {
                ArrayPush(this.m_turfs, Turf.Deserialize(turfs.Map(turf), turf));
            }
            this.RebuildIndex();
        }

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
        }
    }

    // Same fact SenorCincoCore sets once SR5 is readied.
    private final func IsStarted() -> Bool {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(n"sr5_started") != 0;
    }

    private final func GetPlayerFaction() -> FactionIdentifier {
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

    // Handle Decay Rate and Event Rolls
    public final func OnDayPassed(evt: ref<DayPassedEvent>) -> Void {
        for turf in this.m_turfs {
            if turf.NotVisitedFor(1) {
                let vars: TurfAlgoVars = turf.GetVariables();
                let card: wref<FactionScoreCard> = turf.GetScoreCard();
                let faction: FactionIdentifier = this.GetPlayerFaction();
                let decay: Int32 = 
                    CeilF(Cast<Float>(this.m_dayDecayRate) * vars.decayCoefficient);
                let decayed: Int32 = 
                    card.GetScore(faction)
                    - (vars.isCoreTurf ? Cast<Int32>(0.1 * Cast<Float>(decay)) : decay);
                card.SetScore(faction, Max(vars.floor, decayed));
                RedLog.AppendLevel("sr5", "DEBUG", "Daily Decay - "
                    + turf.GetName() + " - "
                    + IntToString(card.GetScore(faction)));
            }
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
        for turf in turfs.KeyList() {
            ArrayPush(this.m_turfs, Turf.Deserialize(turfs.Map(turf), turf));
        }
        this.RebuildIndex();
        // Turf objects were just replaced; re-resolve where the player is.
        this.SyncCurrentTurf();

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
