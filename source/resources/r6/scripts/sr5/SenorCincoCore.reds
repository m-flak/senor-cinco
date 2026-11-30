module sr5

import RedLogger.*
import RedFunctions.Storage.*
import RedFunctions.Json.*

public class SenorCincoCore extends ScriptableSystem {
    private let m_init: Bool;
    private let m_ready: Bool;
    private let m_player: wref<PlayerPuppet>;
    private let m_gang: String;
    private let m_sa_dirty: Bool;

    private let m_turfsys: wref<TurfSystem>;


    public static func GetInstance(gameInstance: GameInstance) -> ref<SenorCincoCore> {
        let container: ref<ScriptableSystemsContainer> = GameInstance.GetScriptableSystemsContainer(gameInstance);
        if !IsDefined(container) {
            return null;
        }
        let system: ref<SenorCincoCore> = container.Get(n"sr5.SenorCincoCore") as SenorCincoCore;
        if IsDefined(system) {
            return system;
        } else {
            return null;
        }
    }

    public func OnAttach() -> Void {
        this.m_init = false;
        this.m_ready = false;
        this.m_sa_dirty = false;
    }

    public func OnDetach() -> Void {
        ModSettings.UnregisterListenerToModifications(this);
    }

    public func OnRestored(saveVersion: Int32, gameVersion: Int32) {
        if !this.m_init {
            this.InitSequence();
        }
    }

    private func OnPlayerAttach(request: ref<PlayerAttachRequest>) {
        if !this.m_init {
            this.InitSequence();
        }
    }

    private func InitSequence() {
        if GameInstance.GetSystemRequestsHandler().IsPreGame() {
            return;
        }
        let gameInstance: GameInstance = GetGameInstance();
        this.m_player = GetPlayer(gameInstance);
        if !IsDefined(this.m_player) {
            return;
        }
        if this.m_player.IsReplacer() {
            return;
        }

        let store: ref<ModStorage>      = ModStorage.Open("sr5");
        let cfgRoot: ref<JsonMap>       = store.ReadJson("settings.json").AsMap();
        let gangFaction: String         = cfgRoot.Text("chosenGang", "?");
        let currentGangFactionId: Int32 = this.GetFact(n"sr5_faction");

        if Equals(gangFaction, "?") {
            RedLog.AppendLevel("sr5", "ERROR", "The critical `chosenGang` config variable couldn't be loaded.");
            return;
        }
        this.m_gang = gangFaction;
        if currentGangFactionId == 0 {
            this.SetFact(n"sr5_faction", DescriptionToFactionIdentifier(gangFaction));
        }

        TurfSystem.GetInstance(gameInstance).Initialize(gameInstance);
        this.m_turfsys = TurfSystem.GetInstance(gameInstance);

        this.m_init = true;

        if !this.IsAlliedWithConfiguredGang() {
            RedLog.AppendLevel("sr5", "ERROR", "Street Allegiance not configured with `" + this.m_gang + "` as allies.");
            return;
        }
        if currentGangFactionId != 0 && DescriptionToFactionIdentifier(gangFaction) != currentGangFactionId {
            RedLog.AppendLevel("sr5", "ERROR", "Switching gangs midgame with SR5 is currently unsupported.");
            return;
        }

        ModSettings.RegisterListenerToModifications(this);
        this.m_ready = true;
        this.SetFact(n"sr5_started", 1);
        this.m_turfsys.SyncMissions();
        RedLog.AppendLevel("sr5", "INFO", "SR5 / Senor Cinco has been successfully initialized and readied!!");
    }

    public cb func OnModVariableChangeAccepted(groupPath: CName, varName: CName) -> Void {
        if Equals(groupPath, n"/mods/Street Allegiance/StreetAllegianceSettings") {
            this.m_sa_dirty = true;
        }
    }

    public cb func OnModSettingsChange() -> Void {
        if this.m_sa_dirty {
            if !this.IsAlliedWithConfiguredGang() {
                RedLog.AppendLevel("sr5", "ERROR", "Street Allegiance not configured with `" + this.m_gang + "` as allies.");
            } else {
                this.m_ready = true;
                this.SetFact(n"sr5_started", 1);
                this.m_turfsys.SyncMissions();
            }
        }
    }

    private func IsAlliedWithConfiguredGang() -> Bool {
        let saFactions: ref<StreetAllegianceFactions> = StreetAllegianceFactions.Create(GetPlayer(this.GetGameInstance()));
        let allied: array<FactionIdentifier> = saFactions.GetPlayerPickedFactions();
        let alliedWithChosen: Bool = false;
        
        for faction in allied {
            if Equals(this.m_gang, DescribeFactionIdentifier(EnumInt(faction))) {
                alliedWithChosen = true;
                break;
            }
        }
        return alliedWithChosen;
    }

    public final func SetFact(factName: CName, value: Int32) -> Void {
        GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(factName, value);
    }

    public final func GetFact(factName: CName) -> Int32 {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(factName);
    }
}