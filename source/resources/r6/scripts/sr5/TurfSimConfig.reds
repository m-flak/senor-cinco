module sr5

import RedFunctions.Json.*

// How long the timed phases of one kind of turf state last, in game days.
// Config: "phases": { "<kind>": { "pending": 1, "recovering": 1 } }
// The active phase has no length: it is when the change happens, and lasts
// until the state says it is done (TurfState.IsActiveDone).
public class TurfPhaseLengths {
    public let pending: Int32;
    public let recovering: Int32;

    public static func FromJson(map: ref<JsonMap>) -> ref<TurfPhaseLengths> {
        let self: ref<TurfPhaseLengths> = new TurfPhaseLengths();
        self.pending = 1;
        self.recovering = 1;
        if IsDefined(map) {
            self.pending = Max(0, map.Int("pending", 1));
            self.recovering = Max(0, map.Int("recovering", 1));
        }
        return self;
    }
}

// World-tick tunables from turf_config.json, read once in
// TurfSystem.Initialize(). Every default below matches the design doc, so a
// missing key behaves as designed.
public class TurfSimConfig {
    // Decay of the player's gang on turfs not visited for graceDays.
    public let decayRatePerDay: Float;
    public let graceDays: Int32;

    // Turf-loss roll on the player's turf during an active contest.
    public let lossChanceCap: Float;

    // A gang within this many points of the owner (or above) contests it.
    public let contestMargin: Int32;
    // Days a side must win to take a contest; per-turf override in the
    // turf's "contestWinsNeeded".
    public let contestWinsNeeded: Int32;
    // Days a flashpoint win counts for; 0 = the turf's contestWinsNeeded,
    // so a flashpoint is decisive.
    public let flashpointWins: Int32;
    // Points the winner of a contest takes from the loser.
    public let winBonusMin: Int32;
    public let winBonusMax: Int32;

    // Expansion and withdrawal (NPC gangs only).
    public let expandAt: Int32;
    public let expansionChaos: Float;
    public let entryMin: Int32;
    public let entryMax: Int32;
    public let maxGangs: Int32;
    public let withdrawBelow: Int32;

    // Slot = TurfStateKind.
    private let m_phases: [ref<TurfPhaseLengths>];

    // Null root = all defaults.
    public static func FromJson(root: ref<JsonMap>) -> ref<TurfSimConfig> {
        let self: ref<TurfSimConfig> = new TurfSimConfig();
        let cfg: ref<JsonMap> = IsDefined(root) ? root : JsonMap.Make();

        // floats: written as 2.0 in the config, see the design doc
        self.decayRatePerDay = cfg.Float("decayRatePerDay", 2.0);
        self.graceDays = cfg.Int("gracePeriodDays", 2);
        self.lossChanceCap = cfg.Float("lossChanceCap", 0.3);
        self.contestMargin = cfg.Int("contestMargin", 10);
        self.contestWinsNeeded = Max(1, cfg.Int("contestWinsNeeded", 1));
        self.flashpointWins = Max(0, cfg.Int("flashpointWins", 0));

        let bonus: ref<JsonMap> = cfg.Map("contestWinBonus");
        self.winBonusMin = IsDefined(bonus) ? bonus.Int("min", 10) : 10;
        self.winBonusMax = Max(self.winBonusMin, IsDefined(bonus) ? bonus.Int("max", 15) : 15);

        let exp: ref<JsonMap> = cfg.Map("expansion");
        if !IsDefined(exp) {
            exp = JsonMap.Make();
        }
        self.expandAt = exp.Int("expandAt", 75);
        self.expansionChaos = exp.Float("chaosChance", 0.02);
        self.entryMin = exp.Int("entryMin", 10);
        self.entryMax = Max(self.entryMin, exp.Int("entryMax", 15));
        self.maxGangs = exp.Int("maxGangs", 4);
        self.withdrawBelow = exp.Int("withdrawBelow", 5);

        let phases: ref<JsonMap> = cfg.Map("phases");
        ArrayResize(self.m_phases, EnumInt(TurfStateKind.Count));
        let k: Int32 = 0;
        while k < EnumInt(TurfStateKind.Count) {
            let key: String = TurfState.KindKey(IntEnum<TurfStateKind>(k));
            self.m_phases[k] = TurfPhaseLengths.FromJson(IsDefined(phases) ? phases.Map(key) : null);
            k += 1;
        }
        return self;
    }

    public final func Phases(kind: TurfStateKind) -> ref<TurfPhaseLengths> {
        return this.m_phases[EnumInt(kind)];
    }

    public final func WinsNeeded(turf: wref<Turf>) -> Int32 {
        if IsDefined(turf) && turf.GetWinsNeeded() > 0 {
            return turf.GetWinsNeeded();
        }
        return this.contestWinsNeeded;
    }

    public final func FlashpointWins(turf: wref<Turf>) -> Int32 {
        return this.flashpointWins > 0 ? this.flashpointWins : this.WinsNeeded(turf);
    }

    public final func RandomWinBonus() -> Int32 {
        return RandRange(this.winBonusMin, this.winBonusMax + 1);
    }
}
