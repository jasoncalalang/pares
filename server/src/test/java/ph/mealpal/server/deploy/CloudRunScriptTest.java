package ph.mealpal.server.deploy;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** Runs {@code deploy/cloud-run.sh} with a stand-in {@code gcloud}, so nothing leaves this machine. */
class CloudRunScriptTest {

    private static final String ISSUER = "https://ref.supabase.co/auth/v1";

    @TempDir Path dir;

    /** What the live service runs with; null for no service yet. */
    private String live;

    private boolean lookupFails;

    @Test
    void turnsAccountsOnWhenTheIssuerIsGiven() throws Exception {
        Run run = deploy("ACCOUNTS_ISSUER=" + ISSUER);
        assertEquals(0, run.exit(), run.output());
        assertTrue(run.deployed().contains("MEALPAL_ACCOUNTS_ISSUER=" + ISSUER), run.deployed());
    }

    @Test
    void aLaterReleaseKeepsAccountsOn() throws Exception {
        live = ISSUER;
        Run run = deploy();
        assertEquals(0, run.exit(), run.output());
        assertTrue(run.deployed().contains("MEALPAL_ACCOUNTS_ISSUER=" + ISSUER), run.deployed());
    }

    @Test
    void theFirstReleaseHasNothingToKeep() throws Exception {
        Run run = deploy();
        assertEquals(0, run.exit(), run.output());
        assertFalse(run.deployed().contains("ACCOUNTS_ISSUER"), run.deployed());
        assertTrue(run.output().contains("nobody will be able to sign in"), run.output());
    }

    @Test
    void accountsGoOffOnlyWhenAskedTo() throws Exception {
        live = ISSUER;
        Run run = deploy("ACCOUNTS_ISSUER=off");
        assertEquals(0, run.exit(), run.output());
        assertFalse(run.deployed().contains("ACCOUNTS_ISSUER"), run.deployed());
    }

    @Test
    void aFailedLookupStopsTheReleaseInsteadOfTurningAccountsOff() throws Exception {
        live = ISSUER;
        lookupFails = true;
        Run run = deploy();
        assertTrue(run.exit() != 0, run.output());
        assertEquals("", run.deployed());
    }

    private record Run(int exit, String output, String deployed) {}

    private Run deploy(String... env) throws IOException, InterruptedException {
        Path deployed = dir.resolve("deployed");
        Path service = dir.resolve("service.json");
        String vars = live == null || live.isEmpty()
                ? ""
                : ", {\"name\": \"MEALPAL_ACCOUNTS_ISSUER\", \"value\": \"" + live + "\"}";
        Files.writeString(service, """
                {"spec": {"template": {"spec": {"containers": [{"env": [
                  {"name": "ANTHROPIC_API_KEY", "valueFrom": {"secretKeyRef": {"key": "latest"}}}%s
                ]}]}}}}
                """.formatted(vars));
        Path gcloud = dir.resolve("gcloud");
        Files.writeString(gcloud, """
                #!/usr/bin/env bash
                case "$1 $2 $3" in
                  "secrets list "*) echo mealpal-db-url ;;
                  "run services list") %s ;;
                  "run services describe") cat '%s' ;;
                  "run deploy "*) printf '%%s\\n' "$*" > '%s' ;;
                  *) echo "unexpected: $*" >&2; exit 9 ;;
                esac
                """.formatted(
                lookupFails ? "exit 1" : live == null ? "true" : "echo mealpal-api", service, deployed));
        assertTrue(gcloud.toFile().setExecutable(true));

        List<String> command = new ArrayList<>(List.of("env", "-u", "ACCOUNTS_ISSUER", "PROJECT=p",
                "PATH=" + dir + ":" + System.getenv("PATH")));
        command.addAll(Arrays.asList(env));
        command.addAll(List.of("bash", "deploy/cloud-run.sh", "deploy"));
        Path output = dir.resolve("output");
        Process process = new ProcessBuilder(command)
                .redirectErrorStream(true)
                .redirectOutput(output.toFile())
                .start();
        assertTrue(process.waitFor(30, TimeUnit.SECONDS), "the script hung");
        return new Run(process.exitValue(), Files.readString(output),
                Files.exists(deployed) ? Files.readString(deployed) : "");
    }
}
