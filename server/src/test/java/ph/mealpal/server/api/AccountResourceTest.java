package ph.mealpal.server.api;

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.empty;
import static org.hamcrest.Matchers.equalTo;
import static org.hamcrest.Matchers.hasItem;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.nullValue;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.quarkus.test.junit.QuarkusTest;
import io.restassured.http.ContentType;
import io.restassured.response.ValidatableResponse;
import io.restassured.specification.RequestSpecification;
import jakarta.inject.Inject;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import ph.mealpal.server.agent.FakeAgent.Turn;
import ph.mealpal.server.agent.SessionEvent.Stop;

@QuarkusTest
class AccountResourceTest {

    @Inject
    FakeAgentBean agent;

    @Inject
    FakeAccountsBean accounts;

    @BeforeEach
    void startClean() {
        accounts.reset();
        agent.reset();
        agent.script(Turn.submitting(Stop.END_TURN, PlanResourceTest.week("tinola")),
                Turn.submitting(Stop.END_TURN, PlanResourceTest.week("adobo")));
    }

    private static RequestSpecification signedIn(String person) {
        return given().header("X-MealPal-Key", "test-key").header("Authorization", "Bearer " + person)
                .contentType(ContentType.JSON);
    }

    private static String readyPlan() {
        String id = PlanResourceTest.newPlan();
        PlanResourceTest.settled(id).body("status", equalTo("ready"));
        return id;
    }

    private static ValidatableResponse save(String person, String plan) {
        return signedIn(person).put("/v1/saved-weeks/" + plan).then();
    }

    @Test
    void aSavedWeekIsThePlansOwnWeekAndIsListed() {
        String plan = readyPlan();
        save("ana", plan).statusCode(200)
                .body("planId", equalTo(plan))
                .body("savedAt", equalTo("2026-12-24T08:00:00.123456Z"))
                .body("request.targetKcal", equalTo(2565))
                .body("request.goal", equalTo("lose"))
                .body("week.days.size()", equalTo(7))
                .body("week.pricePhp", equalTo(1365));
        signedIn("ana").get("/v1/saved-weeks").then().statusCode(200)
                .body("weeks.size()", equalTo(1))
                .body("weeks[0].planId", equalTo(plan))
                .body("weeks[0].savedAt", equalTo("2026-12-24T08:00:00.123456Z"))
                .body("weeks[0].request.budgetPhp", equalTo(2000))
                .body("weeks[0].request.storeIds", hasItem("palengke"))
                // The sum of the meals is not the grocery list's total, so the list shows no price.
                .body("weeks[0].pricePhp", nullValue())
                .body("weeks[0].week", nullValue());
        signedIn("ana").get("/v1/saved-weeks/" + plan).then().statusCode(200)
                .body("week.days[0].meals[1].name", containsString("inola"));
    }

    @Test
    void savingAgainAfterASwapKeepsTheNewMeals() {
        String plan = readyPlan();
        save("ana", plan).statusCode(200);
        given().header("X-MealPal-Key", "test-key").contentType(ContentType.JSON)
                .body("{\"weekday\": \"tue\", \"slot\": \"lunch\"}")
                .post("/v1/plans/" + plan + "/swaps").then().statusCode(202);
        // The old meals are still the plan's week here; saving them would look like the swap was kept.
        save("ana", plan).statusCode(409).body("message", equalTo("The week is still building."));
        PlanResourceTest.settled(plan).body("status", equalTo("ready"));
        save("ana", plan).statusCode(200)
                .body("week.days[1].meals[1].name", equalTo("Chicken adobo with rice"));
        signedIn("ana").get("/v1/saved-weeks").then().body("weeks.size()", equalTo(1));
    }

    @Test
    void aPlanWithNoWeekCannotBeSaved() {
        String building = PlanResourceTest.newPlan();
        save("ana", building).statusCode(409);
        agent.reset();
        agent.script(Turn.submitting(Stop.REFUSAL));
        String failed = PlanResourceTest.newPlan();
        PlanResourceTest.settled(failed).body("status", equalTo("failed"));
        save("ana", failed).statusCode(409).body("message", equalTo("There is no week to save."));
        save("ana", "nope").statusCode(404);
        save("ana", agent.foreignSession()).statusCode(404);
    }

    @Test
    void peopleSeeOnlyTheirOwnWeeks() {
        String plan = readyPlan();
        save("ana", plan).statusCode(200);
        signedIn("ben").get("/v1/saved-weeks").then().statusCode(200).body("weeks", empty());
        signedIn("ben").get("/v1/saved-weeks/" + plan).then().statusCode(404)
                .body("message", equalTo("No saved week " + plan + "."));
        signedIn("ben").delete("/v1/saved-weeks/" + plan).then().statusCode(204);
        signedIn("ana").get("/v1/saved-weeks/" + plan).then().statusCode(200);
    }

    @Test
    void aWeekCanBeRemovedAndRemovingItTwiceIsFine() {
        String plan = readyPlan();
        save("ana", plan).statusCode(200);
        signedIn("ana").delete("/v1/saved-weeks/" + plan).then().statusCode(204);
        signedIn("ana").delete("/v1/saved-weeks/" + plan).then().statusCode(204);
        signedIn("ana").get("/v1/saved-weeks").then().body("weeks", empty());
    }

    @Test
    void deletingTheAccountEndsIt() {
        String plan = readyPlan();
        save("ana", plan).statusCode(200);
        signedIn("ana").delete("/v1/account").then().statusCode(204);
        // The sign-in still reads as good for up to an hour; nothing can be kept with it.
        save("ana", plan).statusCode(401).header("WWW-Authenticate", equalTo("Bearer"))
                .body("message", equalTo("This account has been deleted."));
    }

    @ParameterizedTest
    @CsvSource({"GET,/v1/saved-weeks", "GET,/v1/saved-weeks/x", "PUT,/v1/saved-weeks/x", "DELETE,/v1/saved-weeks/x",
            "DELETE,/v1/account"})
    void everyCallNeedsTheAppKeyAndASignIn(String method, String path) {
        // The header tells the app which of the two is missing.
        RequestSpecification noKey = given().header("Authorization", "Bearer ana").contentType(ContentType.JSON);
        noKey.request(method, path).then().statusCode(401)
                .header("WWW-Authenticate", nullValue()).body("message", equalTo("Missing or wrong X-MealPal-Key."));
        for (String sent : new String[] {null, "", "Bearer", "Bearer ", "Basic ana", "ana", "Bearer stale"}) {
            RequestSpecification call = given().header("X-MealPal-Key", "test-key").contentType(ContentType.JSON);
            if (sent != null) {
                call.header("Authorization", sent);
            }
            call.request(method, path).then().statusCode(401)
                    .header("WWW-Authenticate", equalTo("Bearer"));
        }
        assertTrue(accounts.deleted.isEmpty());
    }

    @Test
    void whenAccountsCannotAnswerItSaysSoWithoutTheDetails() {
        signedIn("no-keys").get("/v1/saved-weeks").then().statusCode(503)
                .header("WWW-Authenticate", nullValue())
                .body("message", equalTo("Accounts are not available right now."))
                .body(not(containsString("secret-host")));
    }

    @Test
    void plansStillNeedNoSignIn() {
        given().header("X-MealPal-Key", "test-key").get("/v1/plans/nope").then().statusCode(404);
    }
}
