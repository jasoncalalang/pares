package ph.mealpal.server.api;

import jakarta.inject.Inject;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.Response.Status;
import java.nio.charset.StandardCharsets;
import java.util.Optional;
import org.eclipse.microprofile.openapi.annotations.Operation;
import org.jboss.logging.Logger;
import ph.mealpal.server.agent.AnthropicEvents;
import ph.mealpal.server.agent.UnsignedEvent;
import ph.mealpal.server.prices.PriceCollector;

/**
 * Where Anthropic posts session events (Console, Manage, Webhooks). When a session stops, whatever it
 * reported goes into the price book; most are planner sessions, which reported nothing.
 *
 * The work is done before the answer: Cloud Run may stop the CPU after it, and anything but a 2xx makes
 * Anthropic send the event again, up to three times in all. This is not part of the app's API, so it
 * is not in openapi.json.
 */
@Path("/webhooks/anthropic")
@Produces(MediaType.APPLICATION_JSON)
@SignedByAnthropic
public class AnthropicWebhookResource {

    private static final Logger LOG = Logger.getLogger(AnthropicWebhookResource.class);

    @Inject
    AnthropicEvents events;

    @Inject
    PriceCollector prices;

    @POST
    @Consumes(MediaType.WILDCARD)
    @Operation(hidden = true)
    public Response receive(byte[] body, @Context HttpHeaders headers) {
        try {
            // The signature covers the bytes as sent, so nothing may parse and rewrite the body first.
            Optional<String> stopped = events.stoppedSession(
                    body == null ? "" : new String(body, StandardCharsets.UTF_8), headers.getRequestHeaders());
            return stopped.map(session -> Response.ok(new Message(collected(session))))
                    .orElseGet(Response::noContent).build();
        } catch (UnsignedEvent e) {
            return Response.status(Status.BAD_REQUEST).entity(new Message(e.getMessage())).build();
        } catch (RuntimeException e) {
            LOG.error("Could not take an event from Anthropic", e);
            return Response.status(Status.SERVICE_UNAVAILABLE)
                    .entity(new Message("The event could not be taken. Send it again.")).build();
        }
    }

    /** Anthropic reads only the status; the words are for a person who runs tools/prices/collect_run.py. */
    private String collected(String session) {
        return switch (prices.collect(session)) {
            case RECORDED -> "Recorded price run " + session + "; the log counts its lines.";
            case ALREADY_RECORDED -> "Price run " + session + " was already recorded.";
            case NOT_A_PRICE_RUN -> session + " left no finished price report.";
            case UNREADABLE -> "The report of price run " + session + " cannot be read; the log says why.";
        };
    }
}
