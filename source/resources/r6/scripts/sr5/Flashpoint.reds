module sr5

import RedFunctions.Json.*

// Takeover mission. Opens on turf the player doesn't own once their score
// there reaches `minScore`; winning it takes the turf.
// Needs "repeatable": true, or it can only ever be won once.
public class Flashpoint extends TurfMission {
    private let m_minScore: Int32;

    protected func OnConfigure(map: ref<JsonMap>) -> Void {
        this.m_minScore = map.Int("minScore", 65);
    }

    // Once open it stays open, even if the score dips, until it is played or
    // the turf becomes the player's.
    public func Evaluate(turf: wref<Turf>) -> Void {
        if this.GetSystem().IsPlayerTurf(turf) {
            this.Close();
        } else {
            if this.GetSystem().GetPlayerScore(turf) >= this.m_minScore {
                this.Open();
            }
        }
    }

    // Losing the turf isn't enough to reopen this, the score gate decides.
    public func OnTurfLost(turf: wref<Turf>) -> Void {}

    // Unlike Evaluate(), also closes one the new gang hasn't earned.
    public func OnGangSwitched(turf: wref<Turf>) -> Void {
        if this.GetSystem().GetPlayerScore(turf) < this.m_minScore {
            this.Close();
        } else {
            this.Evaluate(turf);
        }
    }

    protected func OnWon(turf: wref<Turf>) -> Void {
        this.GetSystem().SetTurfOwner(turf, this.GetSystem().GetPlayerFaction());
    }
}
