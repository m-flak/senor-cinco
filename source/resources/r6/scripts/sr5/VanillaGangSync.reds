module sr5

import RedLogger.*

// Makes the vanilla UI follow the simulation. The map tooltip (and, we
// believe, the district-change notification) reads District_Record.gangs.
// This writes each turf's owner, plus its challenger when contested, into
// its subdistrict record at runtime with TweakXL.
//
// Runtime TweakDB edits are not saved but do outlive a load in the same game
// process, so every load rewrites all turfs, and a save without a gang puts
// the vanilla lists back. In vanilla only parent districts list gangs; the
// subdistrict lists are empty, and the tooltip falls back to the parent's
// list when a subdistrict's is empty.
public abstract class VanillaGangSync {
    // The District record for a subdistrict id (= EnumInt(gamedataDistrict)),
    // found the same way the map tooltip finds it. TDBID.None() if there is
    // none. Init and load only.
    public static func RecordFor(subdistrictId: Int32) -> TweakDBID {
        let rec: wref<District_Record> = MappinUtils.GetDistrictRecord(IntEnum<gamedataDistrict>(subdistrictId));
        if !IsDefined(rec) {
            RedLog.AppendLevel("sr5", "ERROR", "No District record for subdistrict " + IntToString(subdistrictId));
            return TDBID.None();
        }
        return rec.GetID();
    }

    // Owner first, then the challenger; Loner is left out of the list.
    public static func Write(record: TweakDBID, owner: FactionIdentifier, challenger: FactionIdentifier) {
        let gangs: array<TweakDBID>;
        if NotEquals(owner, FactionIdentifier.Loner) {
            ArrayPush(gangs, FactionIdentifierToAffiliationID(owner));
        }
        if NotEquals(challenger, FactionIdentifier.Loner) && NotEquals(challenger, owner) {
            ArrayPush(gangs, FactionIdentifierToAffiliationID(challenger));
        }
        VanillaGangSync.Set(record, gangs);
    }

    // Back to vanilla: an empty subdistrict list.
    public static func Clear(record: TweakDBID) {
        let gangs: array<TweakDBID>;
        VanillaGangSync.Set(record, gangs);
    }

    private static func Set(record: TweakDBID, gangs: array<TweakDBID>) {
        if !TDBID.IsValid(record) {
            return;
        }
        if !TweakDBManager.SetFlat(record + t".gangs", ToVariant(gangs)) {
            RedLog.AppendLevel("sr5", "ERROR", "Could not set gangs on " + TDBID.ToStringDEBUG(record));
            return;
        }
        TweakDBManager.UpdateRecord(record);
    }
}
