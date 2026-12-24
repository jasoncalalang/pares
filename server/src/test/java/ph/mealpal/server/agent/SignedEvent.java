package ph.mealpal.server.agent;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.time.Instant;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/** A webhook delivery signed the way Anthropic signs one, with a key made up for the tests. */
public record SignedEvent(String body, Map<String, List<String>> headers) {

    private static final byte[] KEY = "a key made up for the tests only".getBytes(StandardCharsets.UTF_8);

    /** What the Console would show for {@link #KEY}. */
    public static final String SIGNING_KEY = "whsec_" + Base64.getEncoder().encodeToString(KEY);

    public static SignedEvent of(String type, String sessionId) {
        return at(Instant.now(), """
                {"type": "event", "id": "whe_1", "created_at": "2026-11-22T14:05:22Z",
                 "data": {"type": "%s", "id": "%s", "session_id": "%s",
                          "organization_id": "org", "workspace_id": "wrkspc"}}""".formatted(type, sessionId, sessionId));
    }

    public static SignedEvent at(Instant sentAt, String body) {
        String id = "whe_1";
        String timestamp = Long.toString(sentAt.getEpochSecond());
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(KEY, "HmacSHA256"));
            byte[] signature = mac.doFinal((id + "." + timestamp + "." + body).getBytes(StandardCharsets.UTF_8));
            return new SignedEvent(body, Map.of(
                    "webhook-id", List.of(id),
                    "webhook-timestamp", List.of(timestamp),
                    "webhook-signature", List.of("v1," + Base64.getEncoder().encodeToString(signature))));
        } catch (GeneralSecurityException e) {
            throw new AssertionError(e);
        }
    }
}
