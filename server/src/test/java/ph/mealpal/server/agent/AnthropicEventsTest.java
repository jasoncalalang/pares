package ph.mealpal.server.agent;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.anthropic.client.AnthropicClient;
import com.anthropic.client.okhttp.AnthropicOkHttpClient;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;

/** Runs the SDK's own signature check, so nothing here stands in for it. */
class AnthropicEventsTest {

    private static final AnthropicClient CLIENT = AnthropicOkHttpClient.builder().apiKey("unused").build();

    private final AnthropicEvents events = new AnthropicEvents(() -> CLIENT, Optional.of(SignedEvent.SIGNING_KEY));

    @AfterAll
    static void close() {
        CLIENT.close();
    }

    private Optional<String> stopped(SignedEvent e) throws UnsignedEvent {
        return events.stoppedSession(e.body(), e.headers());
    }

    @Test
    void aSessionThatStoppedIsNamed() throws UnsignedEvent {
        assertEquals(Optional.of("sesn_1"), stopped(SignedEvent.of("session.status_idled", "sesn_1")));
        assertEquals(Optional.of("sesn_2"), stopped(SignedEvent.of("session.status_terminated", "sesn_2")));
    }

    @Test
    void theSessionIdWinsOverTheDeprecatedIdAndEitherWillDo() throws UnsignedEvent {
        assertEquals(Optional.of("sesn_new"), stopped(SignedEvent.at(Instant.now(), """
                {"type": "event", "id": "whe_1", "created_at": "2026-11-22T14:05:22Z",
                 "data": {"type": "session.status_idled", "id": "sesn_old", "session_id": "sesn_new"}}""")));
        assertEquals(Optional.of("sesn_old"), stopped(SignedEvent.at(Instant.now(), """
                {"type": "event", "id": "whe_1", "created_at": "2026-11-22T14:05:22Z",
                 "data": {"type": "session.status_idled", "id": "sesn_old"}}""")));
    }

    @Test
    void anyOtherEventIsNoStoppedSession() throws UnsignedEvent {
        assertEquals(Optional.empty(), stopped(SignedEvent.of("session.status_run_started", "sesn_1")));
        assertEquals(Optional.empty(), stopped(SignedEvent.of("agent.updated", "agent_1")));
        assertEquals(Optional.empty(), stopped(SignedEvent.of("something.anthropic_adds_later", "x_1")));
    }

    @Test
    void anEventThatIsNotSignedWithOurKeyIsRefused() {
        SignedEvent good = SignedEvent.of("session.status_idled", "sesn_1");
        assertThrows(UnsignedEvent.class, () -> events.stoppedSession(good.body() + " ", good.headers()));
        assertThrows(UnsignedEvent.class, () -> events.stoppedSession(good.body(), Map.of()));
        assertThrows(UnsignedEvent.class, () -> stopped(
                SignedEvent.at(Instant.now().minus(Duration.ofMinutes(15)), good.body())), "an old one replayed");
    }

    @Test
    void withoutASigningKeyNothingCanBeChecked() {
        AnthropicEvents unset = new AnthropicEvents(() -> CLIENT, Optional.empty());
        SignedEvent e = SignedEvent.of("session.status_idled", "sesn_1");
        assertThrows(IllegalStateException.class, () -> unset.stoppedSession(e.body(), e.headers()));
    }
}
