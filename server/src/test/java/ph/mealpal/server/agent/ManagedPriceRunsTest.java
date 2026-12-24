package ph.mealpal.server.agent;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.anthropic.client.AnthropicClient;
import com.anthropic.client.okhttp.AnthropicOkHttpClient;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import java.util.logging.Handler;
import java.util.logging.LogRecord;
import java.util.logging.Logger;
import java.util.stream.Collectors;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.prices.PriceRun;

/** The real SDK against a local stand-in for the two endpoints a run is read from. */
class ManagedPriceRunsTest {

    private HttpServer api;
    private AnthropicClient client;
    private ManagedPriceRuns runs;
    private final List<String> asked = new ArrayList<>();
    private int status = 200;
    private String secondPage;
    private String versions = "";
    private String lastStop = stop("idle", "end_turn");

    @BeforeEach
    void start() throws IOException {
        api = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        api.createContext("/", exchange -> {
            asked.add(exchange.getRequestURI().toString());
            boolean events = exchange.getRequestURI().getPath().endsWith("/events");
            boolean second = exchange.getRequestURI().getQuery().contains("page=more");
            String next = !events && !second && secondPage != null ? "\"more\"" : "null";
            String data = events ? lastStop : second ? secondPage : versions;
            byte[] body = ("{\"data\": [" + data + "], \"next_page\": " + next + "}").getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(status, body.length);
            exchange.getResponseBody().write(body);
            exchange.close();
        });
        api.start();
        client = AnthropicOkHttpClient.builder().apiKey("unused").maxRetries(0)
                .baseUrl("http://127.0.0.1:" + api.getAddress().getPort()).build();
        runs = new ManagedPriceRuns(() -> client, Optional.of("memstore_1"));
    }

    @AfterEach
    void stop() {
        client.close();
        api.stop(0);
    }

    private static String version(String path, String operation, String createdAt, String content) {
        return """
                {"type": "memory_version", "id": "memver_%s", "memory_store_id": "memstore_1", "memory_id": "mem_1",
                 "operation": "%s", "created_at": "%s", "path": "%s", "content": %s,
                 "created_by": {"type": "session_actor", "session_id": "sesn_1"}}"""
                .formatted(createdAt.replaceAll("\\D", ""), operation, createdAt, path,
                        content == null ? "null" : "\"" + content + "\"");
    }

    private static String stop(String status, String reason) {
        return """
                {"type": "session.status_%s", "id": "sevt_1", "processed_at": "2026-11-22T14:09:30Z",
                 "stop_reason": {"type": "%s", "event_ids": ["sevt_0"]}}""".formatted(status, reason);
    }

    private void wrote(String... all) {
        versions = List.of(all).stream().collect(Collectors.joining(","));
    }

    @Test
    void theRunIsTheLastPricesFileTheSessionWrote() {
        wrote(version("/sources.md", "modified", "2026-11-22T14:09:00Z", "sources"),
                version("/prices.json", "modified", "2026-11-22T14:01:00Z", "first try"),
                version("/prices.json", "modified", "2026-11-22T14:08:00Z", "revised"),
                version("/archive/prices.json", "created", "2026-11-22T14:10:00Z", "not it"));
        assertEquals(Optional.of(new PriceRun("sesn_1", LocalDate.of(2026, 11, 22), "revised")), runs.find("sesn_1"));

        String url = asked.getFirst();
        assertTrue(url.startsWith("/v1/memory_stores/memstore_1/memory_versions?"), url);
        assertTrue(url.contains("session_id=sesn_1"), url);
        assertTrue(url.contains("view=full"), url);
    }

    @Test
    void aRunThatIsOnlyWaitingForAPersonIsNotFinished() {
        wrote(version("/prices.json", "created", "2026-11-22T14:01:00Z", "half of it"));
        lastStop = stop("idle", "requires_action");
        List<String> warned = new ArrayList<>();
        Handler listener = new Handler() {
            @Override
            public void publish(LogRecord record) {
                warned.add(record.getLevel() + record.getMessage() + Arrays.toString(record.getParameters()));
            }

            @Override
            public void flush() {}

            @Override
            public void close() {}
        };
        Logger log = Logger.getLogger(ManagedPriceRuns.class.getName());
        log.addHandler(listener);
        assertEquals(Optional.empty(), runs.find("sesn_1"));
        log.removeHandler(listener);
        assertTrue(warned.toString().contains("sesn_1"), "a person must hear of it, or it waits for ever: " + warned);

        String url = asked.getLast();
        assertTrue(url.startsWith("/v1/sessions/sesn_1/events?"), url);
        assertTrue(url.contains("order=desc"), url);
        assertTrue(url.contains("session.status_idle") && url.contains("session.status_terminated"), url);
    }

    @Test
    void aRunThatEndedAnyOtherWayIsReadAsItStands() {
        wrote(version("/prices.json", "created", "2026-11-22T14:01:00Z", "what it had"));
        for (String ended : List.of(stop("idle", "end_turn"), stop("idle", "budget_reached"),
                stop("idle", "retries_exhausted"), stop("terminated", "none"))) {
            lastStop = ended;
            assertEquals("what it had", runs.find("sesn_1").orElseThrow().report(), ended);
        }
    }

    @Test
    void aLongHistoryIsReadToItsEnd() {
        wrote(version("/sources.md", "modified", "2026-11-22T14:09:00Z", "sources"));
        secondPage = version("/prices.json", "created", "2026-11-22T14:01:00Z", "on the second page");
        assertEquals("on the second page", runs.find("sesn_1").orElseThrow().report());
    }

    @Test
    void theRunIsDatedInManila() {
        // 17:30 UTC on Sunday is already Monday in Manila.
        wrote(version("/prices.json", "created", "2026-11-22T17:30:00Z", "x"));
        assertEquals(LocalDate.of(2026, 11, 23), runs.find("sesn_1").orElseThrow().runOn());
    }

    @Test
    void aSessionThatLeftNoPricesFileIsNoRun() {
        assertEquals(Optional.empty(), runs.find("sesn_planner"), "it never wrote to the price book");

        wrote(version("/sources.md", "modified", "2026-11-22T14:09:00Z", "sources"));
        assertEquals(Optional.empty(), runs.find("sesn_1"), "it stopped before the prices");

        wrote(version("/prices.json", "deleted", "2026-11-22T14:09:00Z", null),
                version("/prices.json", "modified", "2026-11-22T14:08:00Z", "gone"));
        assertEquals(Optional.empty(), runs.find("sesn_1"), "it deleted them");
    }

    @Test
    void aFailureToReadIsNotMistakenForNoRun() {
        status = 500;
        assertThrows(RuntimeException.class, () -> runs.find("sesn_1"));
        ManagedPriceRuns unset = new ManagedPriceRuns(() -> client, Optional.empty());
        assertThrows(IllegalStateException.class, () -> unset.find("sesn_1"));
    }
}
