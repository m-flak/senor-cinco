module sr5.Ui

@if(ModuleExists("RedWindows"))
import RedWindows.*
import sr5.*

@if(ModuleExists("RedWindows"))
public class Sr5StatusWindow extends ScriptableSystem {

  private let m_ticking: Bool;

  // TurfSystem ref — deferred init, see header. `let` = single
  // assignment: only assign when GetInstance() IsDefined.
  private let m_turfsys: wref<TurfSystem>;

  // Per-turf bar visibility, parallel to TurfSystem.GetTurfs().
  // Toggled from the "My Hoods" combo; session-only.
  private let m_hoodShown: [Bool];
  // Combo labels built from m_hoodShown; rebuilt only when that changes.
  private let m_hoodOptions: [String];

  // What the last full redraw showed. A tick that finds all of these
  // unchanged, and no combo pick, skips the redraw: RedWindows keeps
  // widgets by id, so they keep showing the last values.
  private let m_drawn: Bool;
  private let m_drawnVersion: Int32;
  private let m_drawnFaction: Int32;
  private let m_drawnRank: Int32;
  // The hood bars and combo exist (TurfSystem resolved, not a Loner).
  private let m_hoodsDrawn: Bool;

  private func OnAttach() -> Void {
    this.m_ticking = true;
    this.ScheduleTick(0.5);
  }

  private func OnDetach() -> Void {
    // Session change kills the pending DelayCallback, so clear
    // the flag here — OnAttach() restarts the loop, or it would
    // never tick again. (RedWindows page, "Refresh from
    // Session/Ready" section.)
    this.m_ticking = false;
    this.m_drawn = false;
  }

  private func ScheduleTick(delaySeconds: Float) -> Void {
    if !this.m_ticking {
      return;
    }
    let cb: ref<Sr5StatusTickCallback> = new Sr5StatusTickCallback();
    cb.window = this;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(cb, delaySeconds);
  }

  public func Tick() -> Void {
    if !this.m_ticking {
      return;
    }
    this.UpdateWindow();
    // Fast while the overlay is up (player may be clicking the
    // combo), slow otherwise — the data itself changes rarely.
    let gi: GameInstance = this.GetGameInstance();
    this.ScheduleTick(RedWindowsAPI.IsOverlay(gi) ? 0.25 : 1.5);
  }

  private func UpdateWindow() -> Void {
    let gi: GameInstance = this.GetGameInstance();
    let system: ref<SenorCincoCore> = SenorCincoCore.GetInstance(gi);
    if !IsDefined(system) {
      return;
    }
    let mgr: ref<RWManager> = RWManager.Get(gi);
    if !IsDefined(mgr) {
      return;
    }
    let fresh: Bool = !IsDefined(mgr.FindWindow(n"SenorCinco.Status"));
    let w: ref<RWWindow> = RedWindowsAPI.Window(gi, n"SenorCinco.Status", "SR5 Overview");
    if !IsDefined(w) {
      return;
    }
    // First-ever open only: once the user drags/collapses it,
    // RedWindows' saved geometry wins (same pattern as RW_Logs).
    if fresh && !mgr.HasSavedGeo(n"SenorCinco.Status") {
      Sr5StatusWindow.PlaceDefault(mgr, w);
    }

    // Deferred TurfSystem init (see header): resolve lazily and
    // retry every tick until it lands. Only assign when defined.
    if !IsDefined(this.m_turfsys) {
      let ts: ref<TurfSystem> = TurfSystem.GetInstance(gi);
      if IsDefined(ts) {
        this.m_turfsys = ts;
      }
    }

    let faction: Int32 = system.GetFact(n"sr5_faction");
    let rank: Int32 = system.GetFact(n"sr5_rank");

    // Skip the redraw when nothing changed. The combo is still read every
    // tick; a pick falls through to the full redraw, which handles it.
    if !fresh && this.m_drawn && IsDefined(this.m_turfsys)
        && this.m_drawnVersion == this.m_turfsys.GetVersion()
        && this.m_drawnFaction == faction && this.m_drawnRank == rank {
      if !this.m_hoodsDrawn || w.Combo(n"hood_pick", "", this.m_hoodOptions, 0) == 0 {
        return;
      }
    }
    this.m_drawn = IsDefined(this.m_turfsys);
    if this.m_drawn {
      this.m_drawnVersion = this.m_turfsys.GetVersion();
    }
    this.m_drawnFaction = faction;
    this.m_drawnRank = rank;
    this.m_hoodsDrawn = false;

    w.CollapsingHeader(n"stats", "Stats");

    // Picked on the Mod Settings page; Loner until then.
    let factionText: String;
    if faction == EnumInt(FactionIdentifier.Loner) {
      factionText = "Gang: Loner";
    } else {
      factionText = "Gang: " + DescribeFactionIdentifier(faction);
    }
    w.Text(n"faction", factionText);

    let rankText: String = "Rank: " + Sr5StatusWindow.RankName(rank);
    let nextAt: Int32 = Sr5StatusWindow.NextRankThreshold(rank);
    if nextAt == -1 {
      rankText += " — max rank";
    } else {
      rankText += " — " + rank + "/" + nextAt + " to " + Sr5StatusWindow.RankName(nextAt);
    }
    w.Text(n"rank", rankText);
    w.SectionEnd();

    // Bars 1...N, one per turf, stacked vertically in config
    // order. Each bar is the player faction's score on that
    // turf's score card, with its own id derived from the turf
    // key. Skipped until TurfSystem resolves (deferred init
    // above) and for Loners, who have no score to show.
    if IsDefined(this.m_turfsys) && faction != EnumInt(FactionIdentifier.Loner) {
      let factionId: FactionIdentifier = MakeFactionIdentifier(faction);
      let turfs: [ref<Turf>] = this.m_turfsys.GetTurfs();
      let count: Int32 = ArraySize(turfs);
      let i: Int32;

      // (Re)size the toggles to the turf list; only hoods the player's
      // gang owns/have heavy inf. start shown, the rest are opt-in via the combo.
      if ArraySize(this.m_hoodShown) != count {
        ArrayResize(this.m_hoodShown, count);
        i = 0;
        while i < count {
          this.m_hoodShown[i] = 
            Equals(turfs[i].GetOwner(), factionId) 
              || turfs[i].GetScoreCard().GetScore(factionId) >= 50;
          i += 1;
        }
        this.RebuildHoodOptions(turfs);
      }

      // Everything below is created after the header, so it joins its
      // section and RedWindows hides it while closed. Keep emitting every
      // tick regardless of the return value so scores stay current.
      w.CollapsingHeader(n"turf_scores", "Hood Control");

      // Option 0 is the resting label; picking 1..N flips that hood's
      // bar and snaps back to 0. The dropdown builds its option labels
      // when it opens, so [x]/[ ] always reflects the current state.
      let picked: Int32 = w.Combo(n"hood_pick", "", this.m_hoodOptions, 0);
      if picked > 0 && picked <= count {
        this.m_hoodShown[picked - 1] = !this.m_hoodShown[picked - 1];
        this.RebuildHoodOptions(turfs);
        // Combo() above already stored the old labels on the widget;
        // push the fresh ones so the next dropdown open shows them.
        w.Combo(n"hood_pick", "", this.m_hoodOptions, 0);
        w.SetComboIndex(n"hood_pick", 0);
      }

      i = 0;
      while i < count {
        let t: ref<Turf> = turfs[i];
        let card: wref<FactionScoreCard> = t.GetScoreCard();
        if IsDefined(card) {
          let score: Int32 = card.GetScore(factionId);
          let barId: CName = StringToName("bar_" + t.GetName());
          w.ProgressBar(barId, Sr5StatusWindow.TurfLabel(t.GetName()), Cast<Float>(score) / 100.0);
          w.SetWidgetColor(barId, RWPart.Accent, Sr5StatusWindow.BarColorFor(score));
          w.SetRowVisible(barId, this.m_hoodShown[i]);
        }
        i += 1;
      }
      w.SectionEnd();
      this.m_hoodsDrawn = true;
    }
  }

  // Right edge, under the minimap + quest tracker, collapsed to
  // its title bar. Ink-space units (scale with InkW/InkH), so
  // tweak the fractions, not pixels.
  public static func PlaceDefault(mgr: ref<RWManager>, w: ref<RWWindow>) -> Void {
    w.w = 560.0;
    w.x = mgr.InkW() - w.w - 60.0;
    w.y = mgr.InkH() * 0.55;
    w.collapsed = true;   // only honoured while showTitle is on
    w.ApplyGeometry();
  }

  // ["My Hoods", "[x] Heywood", "[ ] Little China", ...] in turf order.
  private func RebuildHoodOptions(turfs: [ref<Turf>]) -> Void {
    ArrayClear(this.m_hoodOptions);
    ArrayPush(this.m_hoodOptions, "My Hoods");
    let i: Int32 = 0;
    while i < ArraySize(turfs) {
      ArrayPush(this.m_hoodOptions, (this.m_hoodShown[i] ? "[x] " : "[ ] ")
        + Sr5StatusWindow.TurfLabel(turfs[i].GetName()));
      i += 1;
    }
  }

  // "little_china" -> "Little China"
  public static func TurfLabel(key: String) -> String {
    let label: String = "";
    for word in StrSplit(key, "_") {
      if StrLen(word) > 0 {
        if StrLen(label) > 0 {
          label += " ";
        }
        label += StrUpper(StrLeft(word, 1)) + StrRight(word, StrLen(word) - 1);
      }
    }
    return label;
  }

  // Rank names by the FIB VALUE itself, not a 0-6 index:
  // fb_rank is 0 / 1 / 2 / 3 / 5 / 8 / 13. Boss is rank 13.
  // Floored comparisons, so any value maps sanely.
  public static func RankName(rank: Int32) -> String {
    if rank >= 13 { return "Boss"; }
    if rank >= 8 { return "Underboss"; }
    if rank >= 5 { return "Capo"; }
    if rank >= 3 { return "Lieutenant"; }
    if rank >= 2 { return "Enforcer"; }
    if rank >= 1 { return "Shotcaller"; }
    return "Prospect";
  }

  // Next turf count that changes rank, or -1 at Boss (13+).
  // Thresholds are the Fibonacci ladder from the spec:
  // 1 Shotcaller, 2 Enforcer, 3 Lieutenant, 5 Capo,
  // 8 Underboss, 13 Boss.
  public static func NextRankThreshold(owned: Int32) -> Int32 {
    if owned >= 13 { return -1; }
    if owned >= 8 { return 13; }
    if owned >= 5 { return 8; }
    if owned >= 3 { return 5; }
    if owned >= 2 { return 3; }
    if owned >= 1 { return 2; }
    return 1;
  }

  // Bar fill color by influence: green solid (80+), amber
  // flashpoint unlocked (60-79), red below 60. Green is the
  // demo's own value (RW_Demo.reds:84); amber/red match it.
  public static func BarColorFor(influence: Int32) -> HDRColor {
    if influence >= 80 { return new HDRColor(0.3, 1.0, 0.45, 1.0); }
    if influence >= 60 { return new HDRColor(1.0, 0.75, 0.2, 1.0); }
    return new HDRColor(1.0, 0.3, 0.25, 1.0);
  }
}

@if(ModuleExists("RedWindows"))
public class Sr5StatusTickCallback extends DelayCallback {
  public let window: wref<Sr5StatusWindow>;

  public func Call() -> Void {
    if IsDefined(this.window) {
      this.window.Tick();
    }
  }
}
