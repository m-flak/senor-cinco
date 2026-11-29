module sr5.Ui

public class Sr5PinData extends MappinScriptData {
    public let part: CName;
}

// part: n"gang_operation", n"rival_gang_operation", n"flashpoint", n"gang_activity"
public abstract class Sr5Pins {
    public static func Add(game: GameInstance, part: CName, position: Vector4) -> NewMappinID {
        let data: ref<Sr5PinData> = new Sr5PinData();
        data.part = part;

        let pin: MappinData;
        pin.mappinType = t"Mappins.DefaultStaticMappin";
        pin.variant = gamedataMappinVariant.FixerVariant;
        pin.active = true;
        pin.visibleThroughWalls = true;
        pin.scriptData = data;
        return GameInstance.GetMappinSystem(game).RegisterMappin(pin, position);
    }

    public static func Remove(game: GameInstance, id: NewMappinID) -> Void {
        GameInstance.GetMappinSystem(game).UnregisterMappin(id);
    }

    public static func Apply(mappin: wref<IMappin>, icon: inkImageRef) -> Void {
        if !IsDefined(mappin) {
            return;
        }
        let data: ref<Sr5PinData> = mappin.GetScriptData() as Sr5PinData;
        if IsDefined(data) {
            inkImageRef.SetAtlasResource(icon, r"mod\\sr5\\pins\\sr5_pins.inkatlas");
            inkImageRef.SetTexturePart(icon, data.part);
        }
    }
}

// big map
@wrapMethod(BaseWorldMapMappinController)
protected func UpdateIcon() -> Void {
    wrappedMethod();
    Sr5Pins.Apply(this.GetMappin(), this.iconWidget);
}

// minimap
@wrapMethod(MinimapPOIMappinController)
protected final func UpdateIcon() -> Void {
    wrappedMethod();
    Sr5Pins.Apply(this.GetMappin(), this.iconWidget);
}

// in the world
@wrapMethod(QuestMappinController)
protected func UpdateIcon() -> Void {
    wrappedMethod();
    Sr5Pins.Apply(this.GetMappin(), this.iconWidget);
}
