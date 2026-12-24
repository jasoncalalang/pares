package ph.mealpal.server.api;

import jakarta.enterprise.inject.Instance;
import jakarta.inject.Inject;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.PUT;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.Response.Status;
import java.util.NoSuchElementException;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.eclipse.microprofile.openapi.annotations.Operation;
import org.eclipse.microprofile.openapi.annotations.enums.SecuritySchemeType;
import org.eclipse.microprofile.openapi.annotations.headers.Header;
import org.eclipse.microprofile.openapi.annotations.media.Content;
import org.eclipse.microprofile.openapi.annotations.media.Schema;
import org.eclipse.microprofile.openapi.annotations.responses.APIResponse;
import org.eclipse.microprofile.openapi.annotations.security.SecurityRequirement;
import org.eclipse.microprofile.openapi.annotations.security.SecurityRequirementsSet;
import org.eclipse.microprofile.openapi.annotations.security.SecurityScheme;
import org.eclipse.microprofile.openapi.annotations.tags.Tag;
import org.jboss.logging.Logger;
import org.jboss.resteasy.reactive.server.ServerExceptionMapper;
import ph.mealpal.server.accounts.Accounts;
import ph.mealpal.server.accounts.AccountsUnavailable;
import ph.mealpal.server.accounts.InvalidToken;
import ph.mealpal.server.accounts.SavedWeek;
import ph.mealpal.server.accounts.SignIns;
import ph.mealpal.server.plan.FinishedPlan;
import ph.mealpal.server.plan.PlanService;

/**
 * What a signed-in person keeps. The app signs in with Supabase Auth itself and sends the access token
 * here; every call is about the person that token names, so no call says whose weeks it wants.
 */
@Path("/v1")
@Produces(MediaType.APPLICATION_JSON)
@SecurityScheme(securitySchemeName = "signIn", type = SecuritySchemeType.HTTP, scheme = "bearer", bearerFormat = "JWT",
        description = "The access token Supabase Auth gave the person who signed in.")
// One set: the call needs both. Two requirements side by side would mean either.
@SecurityRequirementsSet({@SecurityRequirement(name = "appKey"), @SecurityRequirement(name = "signIn")})
@Tag(name = "Account")
@APIResponse(responseCode = "401",
        description = "With WWW-Authenticate, the sign-in is missing, has expired or belongs to a deleted account. "
                + "Without it, the app key is missing or wrong.",
        headers = @Header(name = HttpHeaders.WWW_AUTHENTICATE, description = "Bearer, when signing in again helps.",
                schema = @Schema(implementation = String.class)),
        content = @Content(mediaType = MediaType.APPLICATION_JSON, schema = @Schema(implementation = Message.class)))
@APIResponse(responseCode = "503", description = "Accounts are off or cannot be reached right now.",
        content = @Content(mediaType = MediaType.APPLICATION_JSON, schema = @Schema(implementation = Message.class)))
public class AccountResource {

    private static final Logger LOG = Logger.getLogger(AccountResource.class);

    private static final Pattern BEARER = Pattern.compile("(?i)Bearer +(\\S+)");

    @Inject
    SignIns signIns;

    /** Looked up once someone is signed in: without a database there is none to make. */
    @Inject
    Instance<Accounts> accounts;

    @Inject
    PlanService plans;

    @Context
    HttpHeaders headers;

    @GET
    @Path("saved-weeks")
    @Operation(summary = "List the saved weeks", description = "The last saved first, without their meals.")
    @APIResponse(responseCode = "200", description = "The person's saved weeks.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = SavedWeeks.class)))
    public SavedWeeks list() {
        UUID user = user();
        return new SavedWeeks(accounts.get().weeks(user));
    }

    @GET
    @Path("saved-weeks/{planId}")
    @Operation(summary = "Read a saved week")
    @APIResponse(responseCode = "200", description = "The week as it was saved.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = SavedWeek.class)))
    @APIResponse(responseCode = "404", description = "The person has not saved this plan.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = Message.class)))
    public Response read(@PathParam("planId") String planId) {
        UUID user = user();
        return accounts.get().week(user, planId)
                .map(week -> Response.ok(week).build())
                .orElseGet(() -> message(Status.NOT_FOUND, "No saved week " + planId + "."));
    }

    @PUT
    @Path("saved-weeks/{planId}")
    @Operation(summary = "Save a plan's week",
            description = "Keeps the plan's week as it stands now. The server reads it from the plan, so there is no "
                    + "body. Saving a plan again replaces its meals and keeps its first date.")
    @APIResponse(responseCode = "200", description = "The week as it is now saved.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = SavedWeek.class)))
    @APIResponse(responseCode = "404", description = "No such plan.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = Message.class)))
    @APIResponse(responseCode = "409", description = "The plan has no finished week: it is building, or it failed.",
            content = @Content(mediaType = MediaType.APPLICATION_JSON,
                    schema = @Schema(implementation = Message.class)))
    public Response save(@PathParam("planId") String planId) {
        UUID user = user();
        FinishedPlan plan;
        try {
            plan = plans.finished(planId);
        } catch (NoSuchElementException e) {
            return message(Status.NOT_FOUND, "No plan " + planId + ".");
        } catch (IllegalStateException e) {
            return message(Status.CONFLICT, e.getMessage());
        }
        return Response.ok(accounts.get().save(user, planId, plan.request(), plan.week())).build();
    }

    @DELETE
    @Path("saved-weeks/{planId}")
    @Operation(summary = "Remove a saved week")
    @APIResponse(responseCode = "204", description = "The week is not saved any more, or never was.")
    public void remove(@PathParam("planId") String planId) {
        UUID user = user();
        accounts.get().remove(user, planId);
    }

    @DELETE
    @Path("account")
    @Operation(summary = "Delete the account",
            description = "Deletes the person's sign-in and every week they saved, at once and for good.")
    @APIResponse(responseCode = "204", description = "The account is gone.")
    public void delete() {
        UUID user = user();
        accounts.get().delete(user);
    }

    private UUID user() {
        String sent = headers.getHeaderString(HttpHeaders.AUTHORIZATION);
        Matcher bearer = BEARER.matcher(sent == null ? "" : sent.strip());
        if (!bearer.matches()) {
            throw new InvalidToken("Sign in first.");
        }
        return signIns.user(bearer.group(1));
    }

    @ServerExceptionMapper
    public Response signInAgain(InvalidToken e) {
        return Response.fromResponse(message(Status.UNAUTHORIZED, e.getMessage()))
                .header(HttpHeaders.WWW_AUTHENTICATE, "Bearer").build();
    }

    @ServerExceptionMapper
    public Response unavailable(AccountsUnavailable e) {
        LOG.error("Accounts did not answer", e);
        return message(Status.SERVICE_UNAVAILABLE, "Accounts are not available right now.");
    }

    private static Response message(Status status, String message) {
        return Response.status(status).type(MediaType.APPLICATION_JSON).entity(new Message(message)).build();
    }
}
