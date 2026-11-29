module sr5

public class SenorCincoUIDService extends ScriptableService {

  // Monotonic counter. 0 = never minted; first MintUID() returns 1.
  // UID 0 is the "no UID yet" sentinel (fresh game, pre-mod save).
  private persistent let nextUID: Int32;

  // Returns a fresh UID, never minted before — until the counter
  // wraps at 2^31 saves, or service storage is wiped (see header).
  public func MintUID() -> Int32 {
    this.nextUID += 1;
    return this.nextUID;
  }

  // Peek without minting. Debug/logging only.
  public func PeekNextUID() -> Int32 {
    return this.nextUID + 1;
  }

  // Lookup helper so callers don't repeat the container call.
  public static func GetInstance() -> ref<SenorCincoUIDService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"sr5.SenorCincoUIDService") as SenorCincoUIDService;
  }

  private cb func OnLoad() {
    // Nothing to register. TurfSystem owns the Session/Ready and
    // Session/BeforeSave hooks and calls MintUID() from them. This
    // service exists only to hold the counter outside every save.
  }
}
