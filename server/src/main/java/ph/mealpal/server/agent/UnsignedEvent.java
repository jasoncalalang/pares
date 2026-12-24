package ph.mealpal.server.agent;

/** A webhook call that does not carry a fresh signature made with our signing key. */
public final class UnsignedEvent extends Exception {

    UnsignedEvent(Throwable cause) {
        super("The event is not signed with this endpoint's key.", cause);
    }
}
