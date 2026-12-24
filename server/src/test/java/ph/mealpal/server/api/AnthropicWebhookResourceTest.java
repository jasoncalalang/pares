package ph.mealpal.server.api;

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.equalTo;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;

import io.quarkus.test.junit.QuarkusTest;
import io.quarkus.test.junit.QuarkusTestProfile;
import io.quarkus.test.junit.TestProfile;
import io.restassured.response.ValidatableResponse;
import io.restassured.specification.RequestSpecification;
import jakarta.inject.Inject;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.agent.SignedEvent;
import ph.mealpal.server.prices.PriceRun;

@QuarkusTest
@TestProfile(AnthropicWebhookResourceTest.WithSigningKey.class)
class AnthropicWebhookResourceTest {

    public static class WithSigningKey implements QuarkusTestProfile {
        @Override
        public Map<String, String> getConfigOverrides() {
            return Map.of("mealpal.prices.webhook-key", SignedEvent.SIGNING_KEY);
        }
    }

    private static final String REPORT = """
            {"prices": [{"ingredientId": "rice", "store": "palengke", "pricePhp": 52, "per": {"qty": 1, "unit": "kg"},
              "source": "DA Bantay Presyo", "sourceUrl": "https://www.da.gov.ph/a.pdf", "observedOn": "2026-11-21"}]}""";

    @Inject
    FakePriceRunsBean runs;

    @Inject
    FakePriceBookBean book;

    @Inject
    FakeAgentBean agent;

    @BeforeEach
    void aRunHasFinished() {
        book.reset();
        runs.written.clear();
        runs.written.put("sesn_1", new PriceRun("sesn_1", LocalDate.of(2026, 11, 22), REPORT));
    }

    /** Anthropic's delivery: signed, and without the app's key. */
    private static ValidatableResponse deliver(SignedEvent event) {
        RequestSpecification request = given().contentType("application/json").body(event.body());
        event.headers().forEach((name, values) -> request.header(name, values.getFirst()));
        return request.post("/webhooks/anthropic").then();
    }

    @Test
    void aFinishedRunLandsInTheBook() {
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(200);
        assertEquals(Set.of("sesn_1"), book.runs.keySet());
    }

    @Test
    void theSignatureIsCheckedOverTheBytesAsSent() {
        deliver(SignedEvent.at(Instant.now(), """
                {"type": "event", "id": "whe_1", "created_at": "2026-11-22T14:05:22Z",
                 "data": {"type": "session.status_idled", "id": "sesn_1", "session_id": "sesn_1", "note": "Piña ₱"}}"""))
                .statusCode(200);
        assertEquals(Set.of("sesn_1"), book.runs.keySet());
    }

    @Test
    void aRepeatedDeliveryAndOtherSessionsAreAcknowledged() {
        // The answer says what was done, for a person who sends the event again by hand.
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(200)
                .body("message", equalTo("Recorded price run sesn_1; the log counts its lines."));
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(200)
                .body("message", equalTo("Price run sesn_1 was already recorded."));
        deliver(SignedEvent.of("session.status_idled", "sesn_planner")).statusCode(200)
                .body("message", equalTo("sesn_planner left no finished price report."));
        runs.written.put("sesn_2", new PriceRun("sesn_2", LocalDate.of(2026, 11, 22), "no prices today"));
        deliver(SignedEvent.of("session.status_idled", "sesn_2")).statusCode(200)
                .body("message", equalTo("The report of price run sesn_2 cannot be read; the log says why."));
        deliver(SignedEvent.of("agent.updated", "agent_1")).statusCode(204);
        assertEquals(Set.of("sesn_1"), book.runs.keySet());
    }

    @Test
    void anEventAnthropicDidNotSignIsRefused() {
        SignedEvent event = SignedEvent.of("session.status_idled", "sesn_1");
        deliver(new SignedEvent(event.body() + " ", event.headers())).statusCode(400);
        given().header("X-MealPal-Key", "test-key").contentType("application/json").body(event.body())
                .post("/webhooks/anthropic").then().statusCode(400);
        given().post("/webhooks/anthropic").then().statusCode(400);
        assertEquals(Set.of(), book.runs.keySet());
    }

    @Test
    void aBodyNoEventWouldHaveIsRefusedUnread() {
        given().contentType("application/json").body("x".repeat(100_000))
                .post("/webhooks/anthropic").then().statusCode(413);
    }

    @Test
    void aFailureOnOurSideAsksForTheEventAgain() {
        book.failure = new IllegalStateException("database is down");
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(503);
        book.failure = null;
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(200);
        assertEquals(Set.of("sesn_1"), book.runs.keySet());
    }

    @Test
    void theAppsCallsStillNeedTheAppsKey() {
        given().get("/v1/plans/sesn_1").then().statusCode(401);
        given().get("/v1/plans/webhooks").then().statusCode(401);
    }

    @Test
    void thePlannerIsBriefedWithTheRunsPrices() {
        // 100 a kilo, near twice the bank's estimate: every rice dish costs more.
        runs.written.put("sesn_1", new PriceRun("sesn_1", LocalDate.of(2026, 11, 22), REPORT.replace("52", "100")));
        String before = kickoff();
        deliver(SignedEvent.of("session.status_idled", "sesn_1")).statusCode(200);
        assertNotEquals(before, kickoff());
    }

    private String kickoff() {
        agent.reset();
        given().header("X-MealPal-Key", "test-key").contentType("application/json").body("""
                {"targetKcal": 2565, "budgetPhp": 2000, "goal": "lose", "storeIds": ["palengke"]}""")
                .post("/v1/plans").then().statusCode(202);
        return agent.messages.getFirst();
    }
}
