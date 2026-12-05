module sr5

import RedLogger.*
import RedFunctions.Json.*

// Doubles as the slot index in Turf.m_states: one state of each kind per turf.
enum TurfStateKind {
    Contest = 0,
    Expansion = 1,
    Withdrawal = 2,
    Count = 3
}

// Same timer logic for every state, so a plain value; promote to a type
// only if a phase gets logic of its own.
enum TurfStatePhase {
    Pending = 0,
    Active = 1,
    Recovering = 2
}

// A change to a turf that is announced before it happens (pending), happens
// (active) and has a cooldown after (recovering). The base class runs the
// timers from TurfSimConfig.Phases(kind); subclasses override the hooks.
// Advanced once a day by TurfSystem.OnDayPassed().
abstract public class TurfState {
    private let m_phase: TurfStatePhase;
    // game day the current phase started
    private let m_phaseStart: Int32;
    private let m_ended: Bool;

    // ---- Override these in a state class ----

    public func GetKind() -> TurfStateKind;

    // True while this state keeps a new contest from opening on its turf.
    public func BlocksContest() -> Bool {
        return false;
    }

    protected func OnPending(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {}
    protected func OnActive(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {}
    protected func OnRecovering(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {}
    protected func OnEnded(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {}

    // Checked daily while pending or active. False = the reason for this
    // state is gone: a pending state ends, an active one starts recovering.
    protected func IsStillValid(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        return true;
    }

    // Base: the change happens in OnActive() and the state moves on to
    // recovering the same day. Override for an open-ended active phase.
    protected func IsActiveDone(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        return true;
    }

    // For the log: "Mox vs Maelstrom".
    protected func Describe() -> String {
        return "";
    }

    protected func SaveFields(map: ref<JsonMap>) -> Void {}
    protected func LoadFields(map: ref<JsonMap>) -> Void {}

    // ----------------------------------------------------------------

    public final func GetPhase() -> TurfStatePhase {
        return this.m_phase;
    }

    public final func IsPhase(phase: TurfStatePhase) -> Bool {
        return Equals(this.m_phase, phase);
    }

    public final func IsEnded() -> Bool {
        return this.m_ended;
    }

    // Starts the pending phase today. Call once, after Turf.SetState().
    public final func Begin(turf: wref<Turf>, sys: wref<TurfSystem>) {
        this.EnterPhase(TurfStatePhase.Pending, turf, sys);
    }

    // One game day: moves through every phase that is due. A pending or
    // recovering length of 0 passes on the day it starts.
    public final func Advance(turf: wref<Turf>, sys: wref<TurfSystem>) {
        let lengths: ref<TurfPhaseLengths> = sys.GetSimConfig().Phases(this.GetKind());
        let steps: Int32 = 0;
        // at most one pass per phase, so a bad override can't loop forever
        while !this.m_ended && steps < 3 {
            let days: Int32 = sys.Today() - this.m_phaseStart;
            if this.IsPhase(TurfStatePhase.Pending) {
                if !this.IsStillValid(turf, sys) {
                    this.End(turf, sys);
                    return;
                }
                if days < lengths.pending {
                    return;
                }
                this.EnterPhase(TurfStatePhase.Active, turf, sys);
            } else {
                if this.IsPhase(TurfStatePhase.Active) {
                    if this.IsStillValid(turf, sys) && !this.IsActiveDone(turf, sys) {
                        return;
                    }
                    this.EnterPhase(TurfStatePhase.Recovering, turf, sys);
                } else {
                    if days < lengths.recovering {
                        return;
                    }
                    this.End(turf, sys);
                    return;
                }
            }
            steps += 1;
        }
    }

    // For states that settle themselves (a contest that was won).
    protected final func StartRecovering(turf: wref<Turf>, sys: wref<TurfSystem>) {
        if !this.m_ended && !this.IsPhase(TurfStatePhase.Recovering) {
            this.EnterPhase(TurfStatePhase.Recovering, turf, sys);
        }
    }

    private final func EnterPhase(phase: TurfStatePhase, turf: wref<Turf>, sys: wref<TurfSystem>) {
        this.m_phase = phase;
        this.m_phaseStart = sys.Today();
        this.Log(turf, TurfState.PhaseKey(phase));
        switch phase {
            case TurfStatePhase.Pending:
                this.OnPending(turf, sys);
                break;
            case TurfStatePhase.Active:
                this.OnActive(turf, sys);
                break;
            default:
                this.OnRecovering(turf, sys);
        }
    }

    private final func End(turf: wref<Turf>, sys: wref<TurfSystem>) {
        this.m_ended = true;
        this.Log(turf, "ended");
        this.OnEnded(turf, sys);
    }

    private final func Log(turf: wref<Turf>, what: String) {
        Sr5Trace("Turf state " + TurfState.KindKey(this.GetKind())
            + " in " + (IsDefined(turf) ? turf.GetName() : "?") + ": " + what
            + (StrLen(this.Describe()) > 0 ? " (" + this.Describe() + ")" : ""));
    }

    // ---- Save / load ----

    // Config and save key of a kind.
    public static func KindKey(kind: TurfStateKind) -> String {
        switch kind {
            case TurfStateKind.Contest: return "contest";
            case TurfStateKind.Expansion: return "expansion";
            case TurfStateKind.Withdrawal: return "withdrawal";
            default: return "";
        }
    }

    public static func PhaseKey(phase: TurfStatePhase) -> String {
        switch phase {
            case TurfStatePhase.Pending: return "pending";
            case TurfStatePhase.Active: return "active";
            default: return "recovering";
        }
    }

    // Kind key -> empty state. Add a line for every state class.
    public static func Make(key: String) -> ref<TurfState> {
        if Equals(key, "contest") { return new ContestState(); }
        if Equals(key, "expansion") { return new ExpansionState(); }
        if Equals(key, "withdrawal") { return new WithdrawalState(); }
        RedLog.AppendLevel("sr5", "ERROR", "Unknown turf state kind " + key);
        return null;
    }

    public final func Save() -> ref<JsonMap> {
        let map: ref<JsonMap> = JsonMap.Make();
        map.PutText("kind", TurfState.KindKey(this.GetKind()));
        map.PutInt("phase", EnumInt(this.m_phase));
        map.PutInt("phaseStart", this.m_phaseStart);
        this.SaveFields(map);
        return map;
    }

    // Null if the entry is unreadable.
    public static func Load(map: ref<JsonMap>) -> ref<TurfState> {
        if !IsDefined(map) {
            return null;
        }
        let self: ref<TurfState> = TurfState.Make(map.Text("kind", ""));
        if !IsDefined(self) {
            return null;
        }
        self.m_phase = IntEnum<TurfStatePhase>(Clamp(map.Int("phase", 0), 0, 2));
        self.m_phaseStart = map.Int("phaseStart", 0);
        self.LoadFields(map);
        return self;
    }
}

// Owner vs challenger. While active, each daily roll (or flashpoint win)
// awards days won; the first side to reach the turf's contestWinsNeeded
// takes it, then the turf recovers. Who rolls:
//   NPC vs NPC (or Loner owner): weighted by score
//   NPC challenging the player:  turf-loss roll; success = challenger's day
//   player is challenger:        no roll; only flashpoints count
public class ContestState extends TurfState {
    private let m_owner: FactionIdentifier;
    private let m_challenger: FactionIdentifier;
    private let m_ownerWins: Int32;
    private let m_challengerWins: Int32;
    // for the log only
    private let m_lastRoll: String;

    public static func Create(owner: FactionIdentifier, challenger: FactionIdentifier) -> ref<ContestState> {
        let self: ref<ContestState> = new ContestState();
        self.m_owner = owner;
        self.m_challenger = challenger;
        return self;
    }

    public func GetKind() -> TurfStateKind {
        return TurfStateKind.Contest;
    }

    public final func GetOwner() -> FactionIdentifier {
        return this.m_owner;
    }

    public final func GetChallenger() -> FactionIdentifier {
        return this.m_challenger;
    }

    public final func GetOwnerWins() -> Int32 {
        return this.m_ownerWins;
    }

    public final func GetChallengerWins() -> Int32 {
        return this.m_challengerWins;
    }

    // Same owner and same challenger as when it opened; a third gang
    // joining is not part of v1, it ends this contest instead.
    protected func IsStillValid(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        return Equals(turf.GetOwner(), this.m_owner) && Equals(sys.GetChallenger(turf), this.m_challenger);
    }

    // Active until a side wins; only Resolve() ends it.
    protected func IsActiveDone(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        return false;
    }

    protected func OnPending(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {
        if Equals(this.m_owner, sys.GetPlayerFaction()) {
            TurfAlerts.Warn(TurfAlerts.TurfTitle(turf) + " CONTESTED");
        }
    }

    // Step 4 of the daily tick.
    public final func RollDay(turf: wref<Turf>, sys: wref<TurfSystem>) {
        if !this.IsPhase(TurfStatePhase.Active) || !IsDefined(turf.GetScoreCard()) {
            return;
        }
        let player: FactionIdentifier = sys.GetPlayerFaction();
        // the player's gang only takes turf by playing
        if Equals(this.m_challenger, player) {
            return;
        }
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        let chance: Float;
        if Equals(this.m_owner, player) {
            chance = sys.LossChance(card.GetScore(player), turf.GetVariables());
        } else {
            let cs: Int32 = card.GetScore(this.m_challenger);
            let os: Int32 = Equals(this.m_owner, FactionIdentifier.Loner) ? 0 : card.GetScore(this.m_owner);
            chance = cs + os <= 0 ? 1.0 : Cast<Float>(cs) / Cast<Float>(cs + os);
        }
        let roll: Float = RandF();
        let challengerDay: Bool = roll < chance;
        this.m_lastRoll = (Equals(this.m_owner, player) ? "loss roll" : "weighted roll")
            + " p(challenger)=" + FloatToStringPrec(chance, 3) + " rolled " + FloatToStringPrec(roll, 3);
        if challengerDay {
            this.m_challengerWins += 1;
        } else {
            this.m_ownerWins += 1;
        }
        Sr5Trace("Contest " + turf.GetName() + " roll: " + this.m_lastRoll
            + " -> day to " + DescribeFactionIdentifier(EnumInt(challengerDay ? this.m_challenger : this.m_owner)));

        let target: Int32 = sys.GetSimConfig().WinsNeeded(turf);
        if this.m_challengerWins >= target {
            this.Resolve(turf, sys, true, false);
        } else {
            if this.m_ownerWins >= target {
                this.Resolve(turf, sys, false, false);
            } else {
                Sr5Trace("Contest " + turf.GetName() + ": " + this.Describe());
            }
        }
    }

    // A flashpoint won by the player's gang while it is the challenger.
    // True if that settled the contest.
    public final func AddFlashpointWin(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        this.m_challengerWins += sys.GetSimConfig().FlashpointWins(turf);
        if this.m_challengerWins >= sys.GetSimConfig().WinsNeeded(turf) {
            this.Resolve(turf, sys, true, true);
            return true;
        }
        Sr5Trace("Contest " + turf.GetName() + " flashpoint: " + this.Describe());
        return false;
    }

    // The loser pays the winner a bonus with a targeted Transfer, except:
    // a flashpoint already moved its points through the mission score, and
    // the player's gang gains nothing from an NPC roll.
    private final func Resolve(turf: wref<Turf>, sys: wref<TurfSystem>, challengerWon: Bool, viaFlashpoint: Bool) {
        // first, so the owner change below can't make it look invalid
        this.StartRecovering(turf, sys);
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        let player: FactionIdentifier = sys.GetPlayerFaction();
        let bonus: Int32 = sys.GetSimConfig().RandomWinBonus();
        let moved: Int32 = 0;

        if challengerWon {
            Sr5Trace("Contest " + turf.GetName() + " won by challenger" + (viaFlashpoint ? " (flashpoint)" : "")
                + ": " + this.Describe());
            if Equals(this.m_owner, player) {
                let loss: ref<TurfActEvent> = new TurfLossEvent();
                loss.Execute(TurfLossPayload.Create(turf, player, this.m_challenger, bonus));
            } else {
                if !viaFlashpoint && NotEquals(this.m_owner, FactionIdentifier.Loner) {
                    moved = card.Transfer(this.m_owner, this.m_challenger, bonus);
                }
                sys.SetTurfOwner(turf, this.m_challenger);
            }
        } else {
            Sr5Trace("Contest " + turf.GetName() + " held by owner: " + this.Describe());
            if NotEquals(this.m_owner, player) && NotEquals(this.m_challenger, player) {
                moved = card.Transfer(this.m_challenger, this.m_owner, bonus);
            }
        }
        // the player's loss moves its points inside TurfLossEvent
        Sr5Trace("Contest " + turf.GetName() + " bonus " + IntToString(bonus) + ", moved "
            + IntToString(moved) + " -> " + card.Describe());
        sys.RecomputeTurf(turf);
    }

    protected func Describe() -> String {
        return DescribeFactionIdentifier(EnumInt(this.m_challenger)) + " " + IntToString(this.m_challengerWins)
            + ", " + DescribeFactionIdentifier(EnumInt(this.m_owner)) + " " + IntToString(this.m_ownerWins);
    }

    protected func SaveFields(map: ref<JsonMap>) -> Void {
        map.PutInt("owner", EnumInt(this.m_owner));
        map.PutInt("challenger", EnumInt(this.m_challenger));
        map.PutInt("ownerWins", this.m_ownerWins);
        map.PutInt("challengerWins", this.m_challengerWins);
    }

    protected func LoadFields(map: ref<JsonMap>) -> Void {
        this.m_owner = MakeFactionIdentifier(map.Int("owner", 0));
        this.m_challenger = MakeFactionIdentifier(map.Int("challenger", 0));
        this.m_ownerWins = map.Int("ownerWins", 0);
        this.m_challengerWins = map.Int("challengerWins", 0);
    }
}

// An NPC gang moving into this turf from a neighbour it owns. Lives on the
// target turf. Active: the gang enters with entryMin..entryMax points, taken
// proportionally from the NPC gangs here (never from the player's gang).
public class ExpansionState extends TurfState {
    private let m_gang: FactionIdentifier;
    private let m_from: String;

    public static func Create(gang: FactionIdentifier, from: String) -> ref<ExpansionState> {
        let self: ref<ExpansionState> = new ExpansionState();
        self.m_gang = gang;
        self.m_from = from;
        return self;
    }

    public func GetKind() -> TurfStateKind {
        return TurfStateKind.Expansion;
    }

    public final func GetGang() -> FactionIdentifier {
        return this.m_gang;
    }

    // Still not here, and still room for another gang.
    protected func IsStillValid(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        return IsDefined(card) && !card.Has(this.m_gang)
            && card.CountActive() < sys.GetSimConfig().maxGangs;
    }

    protected func OnActive(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {
        let cfg: ref<TurfSimConfig> = sys.GetSimConfig();
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        if !IsDefined(card) {
            return;
        }
        let entry: Int32 = RandRange(cfg.entryMin, cfg.entryMax + 1);
        card.SetScoreExcept(this.m_gang, entry, sys.GetPlayerFaction());
        sys.RecomputeTurf(turf);
        Sr5Trace("Expansion " + turf.GetName() + ": " + this.Describe() + " enters at "
            + IntToString(entry) + " -> " + card.Describe());
    }

    protected func Describe() -> String {
        return DescribeFactionIdentifier(EnumInt(this.m_gang)) + " from " + this.m_from;
    }

    protected func SaveFields(map: ref<JsonMap>) -> Void {
        map.PutInt("gang", EnumInt(this.m_gang));
        map.PutText("from", this.m_from);
    }

    protected func LoadFields(map: ref<JsonMap>) -> Void {
        this.m_gang = MakeFactionIdentifier(map.Int("gang", 0));
        this.m_from = map.Text("from", "");
    }
}

// An NPC gang below withdrawBelow leaving this turf. Pending for the
// configured days (3 by default); ends early if the gang recovers or comes
// to own the turf. Active: removed from the scorecard, its points spread
// over the NPC gangs left (never given to the player's gang).
public class WithdrawalState extends TurfState {
    private let m_gang: FactionIdentifier;

    public static func Create(gang: FactionIdentifier) -> ref<WithdrawalState> {
        let self: ref<WithdrawalState> = new WithdrawalState();
        self.m_gang = gang;
        return self;
    }

    public func GetKind() -> TurfStateKind {
        return TurfStateKind.Withdrawal;
    }

    protected func IsStillValid(turf: wref<Turf>, sys: wref<TurfSystem>) -> Bool {
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        return IsDefined(card) && card.Has(this.m_gang)
            && card.GetScore(this.m_gang) < sys.GetSimConfig().withdrawBelow
            && NotEquals(turf.GetOwner(), this.m_gang);
    }

    protected func OnActive(turf: wref<Turf>, sys: wref<TurfSystem>) -> Void {
        let card: wref<FactionScoreCard> = turf.GetScoreCard();
        if !IsDefined(card) {
            return;
        }
        card.RemoveFaction(this.m_gang, sys.GetPlayerFaction());
        sys.RecomputeTurf(turf);
        Sr5Trace("Withdrawal " + turf.GetName() + ": " + this.Describe() + " leaves -> " + card.Describe());
    }

    protected func Describe() -> String {
        return DescribeFactionIdentifier(EnumInt(this.m_gang));
    }

    protected func SaveFields(map: ref<JsonMap>) -> Void {
        map.PutInt("gang", EnumInt(this.m_gang));
    }

    protected func LoadFields(map: ref<JsonMap>) -> Void {
        this.m_gang = MakeFactionIdentifier(map.Int("gang", 0));
    }
}
