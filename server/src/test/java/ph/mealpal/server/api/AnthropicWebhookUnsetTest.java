package ph.mealpal.server.api;

import static io.restassured.RestAssured.given;

import io.quarkus.test.junit.QuarkusTest;
import io.quarkus.test.junit.QuarkusTestProfile;
import io.quarkus.test.junit.TestProfile;
import java.util.Map;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.agent.SignedEvent;

/** A server that was never given a signing key takes nothing: it cannot tell who is calling. */
@QuarkusTest
@TestProfile(AnthropicWebhookUnsetTest.WithoutSigningKey.class)
class AnthropicWebhookUnsetTest {

    /** Says so outright, for a shell that still exports a local server's key. */
    public static class WithoutSigningKey implements QuarkusTestProfile {
        @Override
        public Map<String, String> getConfigOverrides() {
            return Map.of("mealpal.prices.webhook-key", "");
        }
    }

    @Test
    void withoutASigningKeyNoEventIsTaken() {
        SignedEvent event = SignedEvent.of("session.status_idled", "sesn_1");
        given().headers("webhook-id", event.headers().get("webhook-id").getFirst(),
                        "webhook-timestamp", event.headers().get("webhook-timestamp").getFirst(),
                        "webhook-signature", event.headers().get("webhook-signature").getFirst())
                .contentType("application/json").body(event.body())
                .post("/webhooks/anthropic").then().statusCode(503);
    }
}
