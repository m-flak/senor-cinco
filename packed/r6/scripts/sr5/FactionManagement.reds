module sr5

import RedFunctions.Json.*

// These ids are keyed to Street Allegiance's `factions.lua` factions ids
enum FactionIdentifier {
    Loner = 0,
    Maelstrom = 1,
    Mox = 3,
    VoodooBoys = 4,
    TygerClaws = 5,
    Scavengers = 6,
    SixthStreet = 7,
    Valentinos = 8,
    Animals = 9,
    Wraiths = 10,
    Aldecaldos = 11
}

public func MakeFactionIdentifier(value: Int32) -> FactionIdentifier {
    if value == 1 { return FactionIdentifier.Maelstrom; }
    if value == 3 { return FactionIdentifier.Mox; }
    if value == 4 { return FactionIdentifier.VoodooBoys; }
    if value == 5 { return FactionIdentifier.TygerClaws; }
    if value == 6 { return FactionIdentifier.Scavengers; }
    if value == 7 { return FactionIdentifier.SixthStreet; }
    if value == 8 { return FactionIdentifier.Valentinos; }
    if value == 9 { return FactionIdentifier.Animals; }
    if value == 10 { return FactionIdentifier.Wraiths; }
    if value == 11 { return FactionIdentifier.Aldecaldos; }
    return FactionIdentifier.Loner;
}

public func DescribeFactionIdentifier(value: Int32) -> String {
    if value == 1 { return "Maelstrom"; }
    if value == 3 { return "The Mox"; }
    if value == 4 { return "Voodoo Boys"; }
    if value == 5 { return "Tyger Claws"; }
    if value == 6 { return "Scavengers"; }
    if value == 7 { return "6th Street"; }
    if value == 8 { return "Valentinos"; }
    if value == 9 { return "Animals"; }
    if value == 10 { return "Wraiths"; }
    if value == 11 { return "Aldecaldos"; }
    return "Loner";
}

public func DescriptionToFactionIdentifier(value: String) -> Int32 {
    if Equals(value, "Maelstrom") { return 1; }
    if Equals(value, "The Mox") { return 3; }
    if Equals(value, "Voodoo Boys") { return 4; }
    if Equals(value, "Tyger Claws") { return 5; }
    if Equals(value, "Scavengers") { return 6; }
    if Equals(value, "6th Street") { return 7; }
    if Equals(value, "Valentinos") { return 8; }
    if Equals(value, "Animals") { return 9; }
    if Equals(value, "Wraiths") { return 10; }
    if Equals(value, "Aldecaldos") { return 11; }
    return 0;
}

public func AffiliationToFactionIdentifier(faction: gamedataAffiliation) -> FactionIdentifier {
    switch faction {
        case gamedataAffiliation.Maelstrom:
        case gamedataAffiliation.MaelstromAndroid:
            return MakeFactionIdentifier(0);
        case gamedataAffiliation.TygerClaws:
            return MakeFactionIdentifier(1);
        case gamedataAffiliation.Animals:
            return MakeFactionIdentifier(2);
        case gamedataAffiliation.Scavengers:
        case gamedataAffiliation.ScavengersAndroid:
            return MakeFactionIdentifier(3);
        case gamedataAffiliation.Valentinos:
            return MakeFactionIdentifier(4);
        case gamedataAffiliation.VoodooBoys:
            return MakeFactionIdentifier(5);
        case gamedataAffiliation.SixthStreet:
        case gamedataAffiliation.SixthStreetAndroid:
            return MakeFactionIdentifier(6);
        case gamedataAffiliation.Arasaka:
            return MakeFactionIdentifier(7);
        case gamedataAffiliation.Militech:
            return MakeFactionIdentifier(8);
        case gamedataAffiliation.KangTao:
            return MakeFactionIdentifier(9);
        case gamedataAffiliation.TraumaTeam:
            return MakeFactionIdentifier(10);
        case gamedataAffiliation.Wraiths:
        case gamedataAffiliation.WraithsAndroid:
            return MakeFactionIdentifier(11);
        case gamedataAffiliation.Barghest:
            return MakeFactionIdentifier(12);
        case gamedataAffiliation.NCPD:
            return MakeFactionIdentifier(13);
        default:
            return MakeFactionIdentifier(-1);
    }
}

struct FactionEntry {
    public let id: FactionIdentifier;

    // true if enabled in SA settings
    public let toggled: Bool;

    // this entry's position in a bitmask
    // MUST BE A POWER OF 2
    public let mask: Int32;
}

public class StreetAllegianceFactions {
    private let m_sa: ref<StreetAllegianceSettings>;
    // toggled factions, array in order of enum decls
    private let m_tf: array<FactionEntry>;
    // counter of toggled factions
    private let m_tf_cnt: Int32;

    public static func Create(player: ref<PlayerPuppet>) -> ref<StreetAllegianceFactions> {
        let self = new StreetAllegianceFactions();

        self.m_sa = player.streetAllegianceSettings;

        self.m_tf_cnt = 0;
        self.m_tf = [
            new FactionEntry(FactionIdentifier.Loner, !self.m_sa.enabled, 0),
            new FactionEntry(FactionIdentifier.Maelstrom, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.maelstrom), 1),
            new FactionEntry(FactionIdentifier.Mox, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.theMox), 4),
            new FactionEntry(FactionIdentifier.VoodooBoys, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.voodooBoys), 8),
            new FactionEntry(FactionIdentifier.TygerClaws, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.tygerClaws), 16),
            new FactionEntry(FactionIdentifier.Scavengers, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.scavengers), 32),
            new FactionEntry(FactionIdentifier.SixthStreet, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.sixthStreet), 64),
            new FactionEntry(FactionIdentifier.Valentinos, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.valentinos), 128),
            new FactionEntry(FactionIdentifier.Animals, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.animals), 256),
            new FactionEntry(FactionIdentifier.Wraiths, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.wraiths), 512),
            new FactionEntry(FactionIdentifier.Aldecaldos, StreetAllegianceFactions.CountIfToggled(self, self.m_sa.aldecaldos), 1024)
        ];

        return self;
    }

    private static func CountIfToggled(self: ref<StreetAllegianceFactions>, expr: Bool) -> Bool {
        if expr {
            self.m_tf_cnt += 1;
        }
        return expr;
    }

    public func GetPlayerPickedFactions() -> array<FactionIdentifier> {
        let picked: array<FactionIdentifier> = [];

        for faction in this.m_tf {
            if faction.toggled {
                ArrayPush(picked, faction.id);
            }
        }

        return picked;
    }

    public func CountPlayerPickedFactions() -> Int32 {
        return this.m_tf_cnt;
    }

    public func MaskPlayerPickedFactions() -> Int32 {
        let mask: Int32 = 0;

        for faction in this.m_tf {
            if faction.toggled {
                mask += faction.mask;
            }
        }

        return mask;
    }

    public func GetMask(factionId: FactionIdentifier) -> Int32 {
        for faction in this.m_tf {
            if Equals(faction.id, factionId) {
                return faction.mask;
            }
        }

        return 0;
    }

}

public class FactionScoreCard {
    private let m_scores: array<Int32>;
    private let m_factions: array<Int32>;
    
    public static func Create(capacity: Int32) -> ref<FactionScoreCard> {
        let self: ref<FactionScoreCard> = new FactionScoreCard();

        ArrayResize(self.m_scores, capacity);
        ArrayResize(self.m_factions, capacity);

        return self;
    }

    // Shape:
    // {
    //   "capacity": 12,
    //   "scores": { "1": 40, "8": 60 }   // faction id -> score, active factions only
    // }
    public static func Serialize(card: ref<FactionScoreCard>) -> ref<JsonMap> {
        let root: ref<JsonMap> = JsonMap.Make();
        let scores: ref<JsonMap> = JsonMap.Make();
        let size: Int32 = ArraySize(card.m_scores);
        let i: Int32 = 0;

        while i < size {
            if card.m_factions[i] == 1 {
                scores.PutInt(s"\(i)", card.m_scores[i]);
            }
            i += 1;
        }

        root.PutInt("capacity", size);
        root.Put("scores", scores);
        return root;
    }

    // Restores the scores exactly as stored; no rebalancing is applied.
    // Returns null if `map` is missing or has no valid capacity.
    public static func Deserialize(map: ref<JsonMap>) -> ref<FactionScoreCard> {
        if !IsDefined(map) {
            return null;
        }

        let capacity: Int32 = map.Int("capacity", 0);
        if capacity <= 0 {
            return null;
        }

        let card: ref<FactionScoreCard> = FactionScoreCard.Create(capacity);
        let scores: ref<JsonMap> = map.Map("scores");
        if !IsDefined(scores) {
            return card;
        }

        for key in scores.KeyList() {
            let i: Int32 = StringToInt(key, -1);
            if i >= 0 && i < capacity {
                card.m_factions[i] = 1;
                card.m_scores[i] = scores.Int(key, 0);
            }
        }

        return card;
    }

    public func SetScore(faction: FactionIdentifier, score: Int32) {
        let i: Int32 = EnumInt(faction);

        if this.m_factions[i] == 0 {
            this.m_factions[i] = 1;
        }

        // clamp to the valid range of a 100-point total
        if score < 0 { score = 0; }
        if score > 100 { score = 100; }

        this.Rebalance(i, score);
    }

    public func GetScore(faction: FactionIdentifier) -> Int32 {
        return this.m_scores[EnumInt(faction)];
    }

    // Pins the score at `fixed` to `score` and redistributes the remaining
    // points across the other active factions (m_factions[slot] == 1) so the
    // total of all active scores is exactly 100.
    //
    // Other factions keep their relative proportions; if they all sit at 0
    // the remainder is split evenly. Integer rounding leftovers are handed
    // out one point at a time in slot order.
    private func Rebalance(fixed: Int32, score: Int32) {
        let size: Int32 = ArraySize(this.m_scores);
        let remaining: Int32 = 100 - score;
        let othersCount: Int32 = 0;
        let othersTotal: Int32 = 0;
        let j: Int32;

        j = 0;
        while j < size {
            if j != fixed && this.m_factions[j] == 1 {
                othersCount += 1;
                othersTotal += this.m_scores[j];
            }
            j += 1;
        }

        // sole active faction: it has to hold the whole 100
        if othersCount == 0 {
            this.m_scores[fixed] = 100;
            return;
        }

        this.m_scores[fixed] = score;

        let assigned: Int32 = 0;
        j = 0;
        while j < size {
            if j != fixed && this.m_factions[j] == 1 {
                let share: Int32;
                if othersTotal > 0 {
                    share = (remaining * this.m_scores[j]) / othersTotal;
                } else {
                    share = remaining / othersCount;
                }
                this.m_scores[j] = share;
                assigned += share;
            }
            j += 1;
        }

        // floor division loses < 1 point per faction, so one pass covers it
        let leftover: Int32 = remaining - assigned;
        j = 0;
        while j < size && leftover > 0 {
            if j != fixed && this.m_factions[j] == 1 {
                this.m_scores[j] += 1;
                leftover -= 1;
            }
            j += 1;
        }
    }
}