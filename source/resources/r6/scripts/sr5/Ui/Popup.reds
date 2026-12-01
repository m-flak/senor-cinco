module sr5.Ui

public class Sr5Popup extends IScriptable {
    // Message box over the Mod Settings page; null if that page isn't open.
    // Keep the token while the box is up, and register a close listener that
    // drops it.
    public static func Show(text: String, type: GenericMessageNotificationType) -> ref<inkGameNotificationToken> {
        if !ModSettings.GetInstance().isActive {
            return null;
        }
        let layer: ref<inkLayerWrapper> = GameInstance.GetInkSystem().GetLayer(n"inkMenuLayer");
        if !IsDefined(layer) {
            return null;
        }
        for controller in layer.GetGameControllers() {
            let page: ref<ModStngsMainGameController> = controller as ModStngsMainGameController;
            if IsDefined(page) {
                return GenericMessageNotification.Show(page, "SR5 - Senor Cinco", text, type);
            }
        }
        return null;
    }

    public static func Warn(text: String) -> Void {
        let msg: SimpleScreenMessage;
        msg.isShown = true;
        msg.duration = 5.0;
        msg.message = text;
        GameInstance.GetBlackboardSystem(GetGameInstance())
            .Get(GetAllBlackboardDefs().UI_Notifications)
            .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(msg), true);
    }
}

// Shows a warning once the HUD has had time to come up after a load.
public class Sr5WarnCallback extends DelayCallback {
    public let text: String;

    public func Call() -> Void {
        Sr5Popup.Warn(this.text);
    }
}
