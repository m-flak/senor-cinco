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

// Anything that is not a Street Allegiance gang (corps, NCPD, civilians, ...)
// maps to Loner; callers crediting a gang should skip that value.
public func AffiliationToFactionIdentifier(faction: gamedataAffiliation) -> FactionIdentifier {
    switch faction {
        case gamedataAffiliation.Maelstrom:
        case gamedataAffiliation.MaelstromAndroid:
            return FactionIdentifier.Maelstrom;
        case gamedataAffiliation.TheMox:
            return FactionIdentifier.Mox;
        case gamedataAffiliation.VoodooBoys:
            return FactionIdentifier.VoodooBoys;
        case gamedataAffiliation.TygerClaws:
            return FactionIdentifier.TygerClaws;
        case gamedataAffiliation.Scavengers:
        case gamedataAffiliation.ScavengersAndroid:
            return FactionIdentifier.Scavengers;
        case gamedataAffiliation.SixthStreet:
        case gamedataAffiliation.SixthStreetAndroid:
            return FactionIdentifier.SixthStreet;
        case gamedataAffiliation.Valentinos:
            return FactionIdentifier.Valentinos;
        case gamedataAffiliation.Animals:
            return FactionIdentifier.Animals;
        case gamedataAffiliation.Wraiths:
        case gamedataAffiliation.WraithsAndroid:
            return FactionIdentifier.Wraiths;
        case gamedataAffiliation.Aldecaldos:
            return FactionIdentifier.Aldecaldos;
        default:
            return FactionIdentifier.Loner;
    }
}

// The vanilla Affiliation record (Factions.*) for a gang; TDBID.None() for Loner.
public func FactionIdentifierToAffiliationID(faction: FactionIdentifier) -> TweakDBID {
    switch faction {
        case FactionIdentifier.Maelstrom: return t"Factions.Maelstrom";
        case FactionIdentifier.Mox: return t"Factions.TheMox";
        case FactionIdentifier.VoodooBoys: return t"Factions.VoodooBoys";
        case FactionIdentifier.TygerClaws: return t"Factions.TygerClaws";
        case FactionIdentifier.Scavengers: return t"Factions.Scavengers";
        case FactionIdentifier.SixthStreet: return t"Factions.SixthStreet";
        case FactionIdentifier.Valentinos: return t"Factions.Valentinos";
        case FactionIdentifier.Animals: return t"Factions.Animals";
        case FactionIdentifier.Wraiths: return t"Factions.Wraiths";
        case FactionIdentifier.Aldecaldos: return t"Factions.Aldecaldos";
        default: return TDBID.None();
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

    // Guards m_scores and m_factions. Not re-entrant: public methods take it
    // once, and the private *Locked helpers expect it to be held already.
    private let m_lock: RWLock;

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

        // Snapshot under the lock, build the JSON outside of it.
        let cardScores: array<Int32>;
        let cardFactions: array<Int32>;
        if IsDefined(card) {
            RWLock.AcquireShared(card.m_lock);
            cardScores = card.m_scores;
            cardFactions = card.m_factions;
            RWLock.ReleaseShared(card.m_lock);
        }

        let size: Int32 = ArraySize(cardScores);
        let i: Int32 = 0;

        while i < size {
            if cardFactions[i] == 1 {
                scores.PutInt(s"\(i)", cardScores[i]);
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

        // No locking below: the card isn't visible to anyone else yet.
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

    // To change a score relative to its current value use AdjustScore;
    // GetScore followed by SetScore can lose a concurrent update.
    public func SetScore(faction: FactionIdentifier, score: Int32) {
        RWLock.Acquire(this.m_lock);
        this.SetScoreLocked(EnumInt(faction), score);
        RWLock.Release(this.m_lock);
    }

    // Atomically adds `delta` to the faction's score, with the result no
    // lower than `floor`. Returns the score after rebalancing.
    public func AdjustScore(faction: FactionIdentifier, delta: Int32, floor: Int32) -> Int32 {
        let i: Int32 = EnumInt(faction);

        RWLock.Acquire(this.m_lock);
        this.SetScoreLocked(i, Max(Min(floor, this.m_scores[i]), this.m_scores[i] + delta));
        let result: Int32 = this.m_scores[i];
        RWLock.Release(this.m_lock);

        return result;
    }

    public func GetScore(faction: FactionIdentifier) -> Int32 {
        RWLock.AcquireShared(this.m_lock);
        let score: Int32 = this.m_scores[EnumInt(faction)];
        RWLock.ReleaseShared(this.m_lock);

        return score;
    }

    // Strongest other active faction, or Loner if there is none.
    public func GetTopRival(faction: FactionIdentifier) -> FactionIdentifier {
        let mine: Int32 = EnumInt(faction);
        let best: Int32 = 0;
        let i: Int32 = 1;

        RWLock.AcquireShared(this.m_lock);
        while i < ArraySize(this.m_scores) {
            if i != mine && this.m_factions[i] == 1
                && (best == 0 || this.m_scores[i] > this.m_scores[best]) {
                best = i;
            }
            i += 1;
        }
        RWLock.ReleaseShared(this.m_lock);

        return MakeFactionIdentifier(best);
    }

    // The highest other gang whose score is within `margin` of the owner's,
    // or above it; Loner if none. A Loner owner counts as score 0, but only
    // gangs above `margin` challenge it. Gangs at 0 never challenge.
    public func GetChallenger(owner: FactionIdentifier, margin: Int32) -> FactionIdentifier {
        let o: Int32 = EnumInt(owner);
        let best: Int32 = 0;
        let i: Int32 = 1;

        RWLock.AcquireShared(this.m_lock);
        let size: Int32 = ArraySize(this.m_scores);
        // lowest score that still challenges
        let threshold: Int32;
        if o == 0 || o >= size {
            threshold = margin + 1;
        } else {
            threshold = Max(1, this.m_scores[o] - margin);
        }
        while i < size {
            if i != o && this.m_factions[i] == 1 && this.m_scores[i] >= threshold
                && (best == 0 || this.m_scores[i] > this.m_scores[best]) {
                best = i;
            }
            i += 1;
        }
        RWLock.ReleaseShared(this.m_lock);

        return MakeFactionIdentifier(best);
    }

    // Moves up to `amount` points from `from` to `to`; every other faction
    // keeps its score, so the total stays the same. `from` doesn't drop below
    // min(fromFloor, its current score), and moves nothing if inactive.
    // Activates `to` if needed. Returns the points moved.
    public func Transfer(from: FactionIdentifier, to: FactionIdentifier, amount: Int32, opt fromFloor: Int32) -> Int32 {
        let f: Int32 = EnumInt(from);
        let t: Int32 = EnumInt(to);
        let moved: Int32 = 0;

        RWLock.Acquire(this.m_lock);
        let size: Int32 = ArraySize(this.m_scores);
        if amount > 0 && f != t && f >= 0 && f < size && t >= 0 && t < size
            && this.m_factions[f] == 1 {
            moved = Max(0, Min(amount, this.m_scores[f] - fromFloor));
            this.m_scores[f] -= moved;
            this.m_scores[t] += moved;
            this.m_factions[t] = 1;
        }
        RWLock.Release(this.m_lock);

        return moved;
    }

    // For the log: "Maelstrom 34, Tyger Claws 33, Scavengers 33", in slot
    // order. Also reports a broken invariant (total not 100, a score out of
    // range) as " !! <problem>", so a log search for "!!" finds them.
    public func Describe() -> String {
        let text: String = "";
        let total: Int32 = 0;
        let count: Int32 = 0;
        let bad: String = "";
        let i: Int32 = 0;
        RWLock.AcquireShared(this.m_lock);
        while i < ArraySize(this.m_scores) {
            if this.m_factions[i] == 1 {
                let s: Int32 = this.m_scores[i];
                if count > 0 {
                    text += ", ";
                }
                text += DescribeFactionIdentifier(i) + " " + IntToString(s);
                total += s;
                count += 1;
                if s < 0 || s > 100 {
                    bad += " !! score out of range";
                }
                if i == 0 {
                    bad += " !! Loner slot active";
                }
            }
            i += 1;
        }
        RWLock.ReleaseShared(this.m_lock);
        if count > 0 && total != 100 {
            bad += " !! total " + IntToString(total);
        }
        return (count == 0 ? "(empty)" : text) + bad;
    }

    // On the scorecard (has been scored here and not removed).
    public func Has(faction: FactionIdentifier) -> Bool {
        let i: Int32 = EnumInt(faction);
        RWLock.AcquireShared(this.m_lock);
        let has: Bool = i > 0 && i < ArraySize(this.m_factions) && this.m_factions[i] == 1;
        RWLock.ReleaseShared(this.m_lock);
        return has;
    }

    public func CountActive() -> Int32 {
        let n: Int32 = 0;
        let i: Int32 = 1;
        RWLock.AcquireShared(this.m_lock);
        while i < ArraySize(this.m_factions) {
            if this.m_factions[i] == 1 {
                n += 1;
            }
            i += 1;
        }
        RWLock.ReleaseShared(this.m_lock);
        return n;
    }

    // Like SetScore, but `exempt` keeps its score: the points come from (or
    // go to) the other active factions only, proportionally. Falls back to
    // the plain rebalance when no other faction is there to take them.
    public func SetScoreExcept(faction: FactionIdentifier, score: Int32, exempt: FactionIdentifier) {
        let i: Int32 = EnumInt(faction);
        let e: Int32 = EnumInt(exempt);

        RWLock.Acquire(this.m_lock);
        this.m_factions[i] = 1;
        let eScore: Int32 = (e != i && e > 0 && e < ArraySize(this.m_factions) && this.m_factions[e] == 1)
            ? this.m_scores[e] : 0;
        let clamped: Int32 = Max(0, Min(score, 100 - eScore));
        this.m_scores[i] = clamped;
        if !this.DistributeLocked(100 - clamped - eScore, i, e) {
            this.RebalanceLocked(i, clamped);
        }
        RWLock.Release(this.m_lock);
    }

    // Takes the faction off the scorecard; its points go to the other active
    // factions except `exempt`, proportionally (to `exempt` only if it is
    // the last one left).
    public func RemoveFaction(faction: FactionIdentifier, opt exempt: FactionIdentifier) {
        let i: Int32 = EnumInt(faction);
        let e: Int32 = EnumInt(exempt);

        RWLock.Acquire(this.m_lock);
        if i > 0 && i < ArraySize(this.m_factions) && this.m_factions[i] == 1 {
            this.m_factions[i] = 0;
            this.m_scores[i] = 0;
            let eActive: Bool = e > 0 && e < ArraySize(this.m_factions) && this.m_factions[e] == 1;
            let eScore: Int32 = eActive ? this.m_scores[e] : 0;
            if !this.DistributeLocked(100 - eScore, e, -1) && eActive {
                this.m_scores[e] = 100;
            }
        }
        RWLock.Release(this.m_lock);
    }

    // Sets the active factions other than skipA and skipB to sum to `total`,
    // keeping their proportions (an even split if they are all at 0).
    // False if there is no such faction. Caller must hold m_lock exclusively.
    private func DistributeLocked(total: Int32, skipA: Int32, skipB: Int32) -> Bool {
        let size: Int32 = ArraySize(this.m_scores);
        let count: Int32 = 0;
        let sum: Int32 = 0;
        let j: Int32 = 0;
        while j < size {
            if j != skipA && j != skipB && this.m_factions[j] == 1 {
                count += 1;
                sum += this.m_scores[j];
            }
            j += 1;
        }
        if count == 0 {
            return false;
        }

        let assigned: Int32 = 0;
        j = 0;
        while j < size {
            if j != skipA && j != skipB && this.m_factions[j] == 1 {
                let share: Int32 = sum > 0 ? (total * this.m_scores[j]) / sum : total / count;
                this.m_scores[j] = share;
                assigned += share;
            }
            j += 1;
        }

        // floor division loses < 1 point per faction, so one pass covers it
        let leftover: Int32 = total - assigned;
        j = 0;
        while j < size && leftover > 0 {
            if j != skipA && j != skipB && this.m_factions[j] == 1 {
                this.m_scores[j] += 1;
                leftover -= 1;
            }
            j += 1;
        }
        return true;
    }

    // Caller must hold m_lock exclusively.
    private func SetScoreLocked(i: Int32, score: Int32) {
        if this.m_factions[i] == 0 {
            this.m_factions[i] = 1;
        }

        // clamp to the valid range of a 100-point total
        if score < 0 { score = 0; }
        if score > 100 { score = 100; }

        this.RebalanceLocked(i, score);
    }

    // Pins the score at `fixed` to `score` and redistributes the remaining
    // points across the other active factions (m_factions[slot] == 1) so the
    // total of all active scores is exactly 100.
    //
    // Other factions keep their relative proportions; if they all sit at 0
    // the remainder is split evenly. Integer rounding leftovers are handed
    // out one point at a time in slot order.
    //
    // Caller must hold m_lock exclusively.
    private func RebalanceLocked(fixed: Int32, score: Int32) {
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