module sr5

import RedFunctions.Json.*

// Takeover mission. Opens on turf the player doesn't own once the player's
// gang is its challenger (see TurfSystem.GetChallenger); winning it takes the
// turf. The win score is taken from the defeated owner unless the config
// sets "against" to something else.
// Needs "repeatable": true, or it can only ever be won once.
public class Flashpoint extends TurfMission {
    protected func DefaultOpponent() -> ref<MissionOpponent> {
        return new OwnerOpponent();
    }

    // Once open it stays open, even if the player's gang stops being the
    // challenger, until it is played or the turf becomes the player's.
    public func Evaluate(turf: wref<Turf>) -> Void {
        if this.GetSystem().IsPlayerTurf(turf) {
            this.Close();
        } else {
            if this.GetSystem().IsPlayerChallenger(turf) {
                this.Open();
            }
        }
    }

    // Losing the turf isn't enough to reopen this, the challenger gate decides.
    public func OnTurfLost(turf: wref<Turf>) -> Void {}

    // Unlike Evaluate(), also closes one the new gang hasn't earned.
    public func OnGangSwitched(turf: wref<Turf>) -> Void {
        if !this.GetSystem().IsPlayerChallenger(turf) {
            this.Close();
        } else {
            this.Evaluate(turf);
        }
    }

    // Counts toward the turf's contest, if one is active; decisive unless
    // flashpointWins is set below the turf's contestWinsNeeded.
    protected func OnWon(turf: wref<Turf>) -> Void {
        this.GetSystem().OnFlashpointWon(turf);
    }
}
