package ph.mealpal.server.agent;

import com.anthropic.client.AnthropicClient;
import com.anthropic.core.JsonValue;
import com.anthropic.core.UnwrapWebhookParams;
import com.anthropic.core.http.Headers;
import com.anthropic.errors.AnthropicWebhookException;
import com.anthropic.models.beta.webhooks.UnwrapWebhookEvent;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.function.Supplier;

/**
 * Reads the events Anthropic posts to the server's webhook. The SDK checks the signature, which is
 * what tells Anthropic's call from anyone else's, and refuses an event sent more than a few minutes ago.
 */
public final class AnthropicEvents {

    private static final Set<String> STOPPED = Set.of("session.status_idled", "session.status_terminated");

    private final Supplier<AnthropicClient> client;
    private final Optional<String> signingKey;

    public AnthropicEvents(Supplier<AnthropicClient> client, Optional<String> signingKey) {
        this.client = client;
        this.signingKey = signingKey;
    }

    /** The session the event says has stopped working; empty for every other event. {@code body} is as received. */
    public Optional<String> stoppedSession(String body, Map<String, List<String>> headers) throws UnsignedEvent {
        String key = signingKey.orElseThrow(() -> new IllegalStateException(
                "mealpal.prices.webhook-key is not set; it is shown once when the webhook is added in the Console"));
        UnwrapWebhookEvent event;
        try {
            event = client.get().beta().webhooks().unwrap(UnwrapWebhookParams.builder()
                    .body(body)
                    .headers(Headers.builder().putAll(headers).build())
                    .secret(key)
                    .build());
        } catch (AnthropicWebhookException e) {
            throw new UnsignedEvent(e);
        }
        Map<String, JsonValue> data = event.data()._json().flatMap(AnthropicEvents::object).orElse(Map.of());
        if (!text(data, "type").filter(STOPPED::contains).isPresent()) {
            return Optional.empty();
        }
        // The payload's id is deprecated for session_id, which the SDK's typed event does not have yet.
        return text(data, "session_id").or(() -> text(data, "id"));
    }

    // JsonValue extends a raw JsonField, so its accessors come back untyped.
    @SuppressWarnings("unchecked")
    private static Optional<Map<String, JsonValue>> object(JsonValue value) {
        return (Optional<Map<String, JsonValue>>) (Optional<?>) value.asObject();
    }

    @SuppressWarnings("unchecked")
    private static Optional<String> text(Map<String, JsonValue> object, String field) {
        JsonValue value = object.get(field);
        return value == null ? Optional.empty() : (Optional<String>) (Optional<?>) value.asString();
    }
}
