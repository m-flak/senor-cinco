module sr5

import RedLogger.*
import sr5.Ui.*

public class SenorCincoCore extends ScriptableSystem {
    private let m_init: Bool;
    private let m_player: wref<PlayerPuppet>;
    private let m_settings: ref<Sr5Settings>;

    // Changed on the settings page since the last OnModSettingsChange
    private let m_sa_dirty: Bool;
    private let m_apply_dirty: Bool;

    // Open message box, and the gang it asks about
    private let m_popup: ref<inkGameNotificationToken>;
    private let m_pendingGang: FactionIdentifier;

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
        this.m_sa_dirty = false;
        this.m_apply_dirty = false;
    }

    public func OnDetach() -> Void {
        this.m_popup = null;
        ModSettings.UnregisterListenerToModifications(this);
        if IsDefined(this.m_settings) {
            ModSettings.UnregisterListenerToClass(this.m_settings);
        }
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

        // BYPASS THE MENU FLOW
        if Equals(this.GetGang(), FactionIdentifier.Loner) {
            this.SetFact(n"sr5_faction", EnumInt(DevGang()));
        }

        TurfSystem.GetInstance(gameInstance).Initialize(gameInstance);
        this.m_turfsys = TurfSystem.GetInstance(gameInstance);

        this.m_init = true;

        // A tick left over from the main menu or another save must not act on
        // this one. Untick before listening, so it isn't taken for a request.
        this.m_settings = new Sr5Settings();
        ModSettings.RegisterListenerToClass(this.m_settings);
        this.m_settings.UntickApply();
        ModSettings.RegisterListenerToModifications(this);

        if Equals(this.GetGang(), FactionIdentifier.Loner) {
            RedLog.AppendLevel("sr5", "INFO", "No gang in this save, SR5 is asleep.");
            return;
        }

        this.Start();

        if !this.IsAlliedWith(this.GetGang()) {
            let warning: ref<Sr5WarnCallback> = new Sr5WarnCallback();
            warning.text = this.NotAlliedText(this.GetGang());
            RedLog.AppendLevel("sr5", "WARN", warning.text);
            GameInstance.GetDelaySystem(gameInstance).DelayCallback(warning, 5.0);
        }
    }

    private func Start() {
        this.SetFact(n"sr5_started", 1);
        this.m_turfsys.SyncMissions();
        RedLog.AppendLevel("sr5", "INFO", "SR5 / Senor Cinco has been successfully initialized and readied!!");
    }

    // Only take note here: Mod Settings is mid-save and holding its lock.
    public cb func OnModVariableChangeAccepted(groupPath: CName, varName: CName) -> Void {
        if Equals(groupPath, n"/mods/Street Allegiance/StreetAllegianceSettings") {
            this.m_sa_dirty = true;
        }
        if Equals(groupPath, n"/mods/SR5 - Senor Cinco/sr5.Sr5Settings") && Equals(varName, n"applyToSave") {
            this.m_apply_dirty = true;
        }
    }

    public cb func OnModSettingsChange() -> Void {
        let saChanged: Bool = this.m_sa_dirty;
        let applyChanged: Bool = this.m_apply_dirty;
        this.m_sa_dirty = false;
        this.m_apply_dirty = false;

        if applyChanged && this.m_settings.applyToSave {
            let gang: FactionIdentifier = this.m_settings.GetGang();
            // re-enters this function, with the box no longer ticked
            this.m_settings.UntickApply();
            this.RequestGang(gang);
            return;
        }

        let current: FactionIdentifier = this.GetGang();
        if saChanged && NotEquals(current, FactionIdentifier.Loner) && !this.IsAlliedWith(current) {
            this.Tell(this.NotAlliedText(current));
        }
    }

    // Join or switch, if allowed. Leaving a gang asks first.
    private func RequestGang(gang: FactionIdentifier) {
        let refusal: String = this.GetRefusal(gang);
        if NotEquals(refusal, "") {
            this.Tell(refusal);
            return;
        }
        if Equals(this.GetGang(), FactionIdentifier.Loner) {
            this.SetGang(gang);
            return;
        }
        this.m_pendingGang = gang;
        this.m_popup = Sr5Popup.Show("Leave " + this.GangName(this.GetGang()) + " and join "
            + this.GangName(gang) + "? Your rank resets to 0.", GenericMessageNotificationType.YesNo);
        if IsDefined(this.m_popup) {
            this.m_popup.RegisterListener(this, n"OnSwitchAnswered");
        } else {
            this.Tell("Open the SR5 page in Mod Settings to switch gangs.");
        }
    }

    protected cb func OnSwitchAnswered(data: ref<inkGameNotificationData>) -> Bool {
        let answer: ref<GenericMessageNotificationCloseData> = data as GenericMessageNotificationCloseData;
        let gang: FactionIdentifier = this.m_pendingGang;
        this.m_popup = null;
        this.m_pendingGang = FactionIdentifier.Loner;

        // anything but a Yes is a no
        if !IsDefined(answer) || NotEquals(answer.result, GenericMessageNotificationResult.Yes) {
            return false;
        }
        let refusal: String = this.GetRefusal(gang);
        if NotEquals(refusal, "") {
            this.Tell(refusal);
        } else {
            this.SetGang(gang);
        }
        return false;
    }

    // Why V can't join this gang right now; empty if they can.
    private func GetRefusal(gang: FactionIdentifier) -> String {
        if Equals(gang, FactionIdentifier.Loner) {
            return "Choose a gang first.";
        }
        if Equals(gang, this.GetGang()) {
            return "You're already with " + this.GangName(gang) + ".";
        }
        if !this.IsAlliedWith(gang) {
            return "Select " + this.GangName(gang) + " in Street Allegiance first, then apply again.";
        }
        if this.m_turfsys.HasActiveMission() {
            return "Finish your current turf mission first.";
        }
        let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance());
        if !IsDefined(player) || player.IsInCombat() {
            return "You can't do that in combat.";
        }
        return "";
    }

    private func SetGang(gang: FactionIdentifier) {
        if Equals(this.GetGang(), FactionIdentifier.Loner) {
            // unset, so Initialize() builds fresh turfs
            this.SetFact(n"sr5_started", 0);
            this.SetFact(n"sr5_faction", EnumInt(gang));
            this.m_turfsys.Initialize(this.GetGameInstance());
            this.Start();
        } else {
            this.m_turfsys.SwitchGang(gang);
        }
        RedLog.AppendLevel("sr5", "INFO", "Now with " + this.GangName(gang));
        this.Tell("You're with " + this.GangName(gang) + " now.");
    }

    // Message box on the settings page, or a warning on the HUD without it.
    private func Tell(text: String) {
        this.m_popup = Sr5Popup.Show(text, GenericMessageNotificationType.OK);
        if IsDefined(this.m_popup) {
            this.m_popup.RegisterListener(this, n"OnMessageClosed");
        } else {
            Sr5Popup.Warn(text);
        }
    }

    protected cb func OnMessageClosed(data: ref<inkGameNotificationData>) -> Bool {
        this.m_popup = null;
        return false;
    }

    private func GetGang() -> FactionIdentifier {
        return MakeFactionIdentifier(this.GetFact(n"sr5_faction"));
    }

    // For use mid-sentence: "the Valentinos", "Maelstrom".
    private func GangName(gang: FactionIdentifier) -> String {
        if Equals(gang, FactionIdentifier.Mox) { return "the Mox"; }
        let name: String = DescribeFactionIdentifier(EnumInt(gang));
        if Equals(gang, FactionIdentifier.Maelstrom) || Equals(gang, FactionIdentifier.SixthStreet) {
            return name;
        }
        return "the " + name;
    }

    private func NotAlliedText(gang: FactionIdentifier) -> String {
        return "SR5: select " + this.GangName(gang) + " in Street Allegiance.";
    }

    // Selected in Street Allegiance; Neutral and Friendly are both fine.
    private func IsAlliedWith(gang: FactionIdentifier) -> Bool {
        let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance());
        if !IsDefined(player) || !IsDefined(player.streetAllegianceSettings) || !player.streetAllegianceSettings.enabled {
            return false;
        }
        return ArrayContains(StreetAllegianceFactions.Create(player).GetPlayerPickedFactions(), gang);
    }

    public final func SetFact(factName: CName, value: Int32) -> Void {
        GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(factName, value);
    }

    public final func GetFact(factName: CName) -> Int32 {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(factName);
    }
}

@if(ModuleExists("sr5dev"))
func DevGang() -> FactionIdentifier { return FactionIdentifier.TygerClaws; }

@if(!ModuleExists("sr5dev"))
func DevGang() -> FactionIdentifier { return FactionIdentifier.Loner; }
