module sr5

// Must stay 0, 1, 2... without gaps: Mod Settings mixes up a value and its
// dropdown row. So these are NOT faction ids, see Sr5Settings.GetGang().
// It saves the names, so never rename one that has shipped.
enum Sr5Gang {
    NotChosen = 0,
    Maelstrom = 1,
    Mox = 2,
    VoodooBoys = 3,
    TygerClaws = 4,
    Scavengers = 5,
    SixthStreet = 6,
    Valentinos = 7,
    Animals = 8,
    Wraiths = 9,
    Aldecaldos = 10
}

// The Mod Settings page. Global to every save: the gang V is actually in is
// the sr5_faction fact. `gang` is only who to join when the box is applied.
public class Sr5Settings extends IScriptable {
    @runtimeProperty("ModSettings.mod", "SR5 - Senor Cinco")
    @runtimeProperty("ModSettings.displayName", "Gang")
    @runtimeProperty("ModSettings.description", "The gang to join. Select the same gang in Street Allegiance. Does nothing until applied to a save.")
    @runtimeProperty("ModSettings.displayValues.NotChosen", "Choose a gang")
    @runtimeProperty("ModSettings.displayValues.Maelstrom", "Maelstrom")
    @runtimeProperty("ModSettings.displayValues.Mox", "The Mox")
    @runtimeProperty("ModSettings.displayValues.VoodooBoys", "Voodoo Boys")
    @runtimeProperty("ModSettings.displayValues.TygerClaws", "Tyger Claws")
    @runtimeProperty("ModSettings.displayValues.Scavengers", "Scavengers")
    @runtimeProperty("ModSettings.displayValues.SixthStreet", "6th Street")
    @runtimeProperty("ModSettings.displayValues.Valentinos", "Valentinos")
    @runtimeProperty("ModSettings.displayValues.Animals", "Animals")
    @runtimeProperty("ModSettings.displayValues.Wraiths", "Wraiths")
    @runtimeProperty("ModSettings.displayValues.Aldecaldos", "Aldecaldos")
    public let gang: Sr5Gang = Sr5Gang.NotChosen;

    // No ModSettings.dependency here: GetVars() leaves hidden variables out,
    // so UntickApply() couldn't find it.
    @runtimeProperty("ModSettings.mod", "SR5 - Senor Cinco")
    @runtimeProperty("ModSettings.displayName", "Apply to current save")
    @runtimeProperty("ModSettings.description", "Join the chosen gang in the save you're playing, then untick. Leaving a gang resets your rank.")
    public let applyToSave: Bool = false;

    // Loner if none is chosen.
    public final func GetGang() -> FactionIdentifier {
        switch this.gang {
            case Sr5Gang.Maelstrom: return FactionIdentifier.Maelstrom;
            case Sr5Gang.Mox: return FactionIdentifier.Mox;
            case Sr5Gang.VoodooBoys: return FactionIdentifier.VoodooBoys;
            case Sr5Gang.TygerClaws: return FactionIdentifier.TygerClaws;
            case Sr5Gang.Scavengers: return FactionIdentifier.Scavengers;
            case Sr5Gang.SixthStreet: return FactionIdentifier.SixthStreet;
            case Sr5Gang.Valentinos: return FactionIdentifier.Valentinos;
            case Sr5Gang.Animals: return FactionIdentifier.Animals;
            case Sr5Gang.Wraiths: return FactionIdentifier.Wraiths;
            case Sr5Gang.Aldecaldos: return FactionIdentifier.Aldecaldos;
        }
        return FactionIdentifier.Loner;
    }

    // Writing the field directly wouldn't reach Mod Settings. A tick that was
    // never applied is dropped too. AcceptChanges() commits every mod's pending
    // changes, so it's only called if the tick was applied. Never call this
    // from OnModVariableChangeAccepted: Mod Settings holds its lock there.
    public final func UntickApply() -> Void {
        let applied: Bool = this.applyToSave;
        for option in ModSettings.GetVars(n"SR5 - Senor Cinco", n"None") {
            let box: ref<ModConfigVarBool> = option as ModConfigVarBool;
            if IsDefined(box) && Equals(box.GetName(), n"applyToSave") {
                box.SetValue(false);
            }
        }
        if applied {
            ModSettings.AcceptChanges();
        }
    }
}
