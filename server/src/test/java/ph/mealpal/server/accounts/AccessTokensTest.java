package ph.mealpal.server.accounts;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
import org.jose4j.jws.AlgorithmIdentifiers;
import org.jose4j.keys.HmacKey;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

class AccessTokensTest {

    private static final UUID ANA = UUID.fromString("693d3a76-9982-4253-8390-5a6834eb25bf");

    private final FakeAuth auth = new FakeAuth();
    private final AccessTokens tokens = new AccessTokens(auth.issuer());

    @AfterEach
    void stop() {
        auth.close();
    }

    private void refused(String token) {
        InvalidToken e = assertThrows(InvalidToken.class, () -> tokens.user(token));
        assertFalse(String.valueOf(e.getMessage()).contains("ana@example.com"), "no token text in the message");
    }

    @Test
    void aGoodTokenNamesItsPerson() {
        assertEquals(ANA, tokens.user(auth.token(ANA)));
    }

    @Test
    void theKeysAreFetchedOnceForManyTokens() {
        for (int i = 0; i < 5; i++) {
            tokens.user(auth.token(UUID.randomUUID()));
        }
        assertEquals(1, auth.keyRequests.get());
    }

    @Test
    void anExpiredTokenIsRefused() {
        refused(auth.token(ANA, c -> c.setExpirationTimeMinutesInTheFuture(-2)));
        refused(auth.token(ANA, c -> c.unsetClaim("exp")));
    }

    @Test
    void aTokenFromElsewhereOrForSomethingElseIsRefused() {
        refused(auth.token(ANA, c -> c.setIssuer("https://other.supabase.co/auth/v1")));
        refused(auth.token(ANA, c -> c.setAudience("anon")));
        refused(auth.token(ANA, c -> c.unsetClaim("aud")));
        refused(auth.token(ANA, c -> c.setSubject("ana")));
        refused(auth.token(ANA, c -> c.unsetClaim("sub")));
    }

    @Test
    void anotherKeysSignatureIsRefusedEvenUnderTheRightKeyId() {
        refused(FakeAuth.sign(auth.claims(ANA, c -> {}), FakeAuth.newKey("key-1"),
                AlgorithmIdentifiers.ECDSA_USING_P256_CURVE_AND_SHA256));
    }

    @Test
    void onlyPublicKeySignaturesCount() {
        // An unsigned token, and one signed with the public key as if it were a shared secret.
        refused(FakeAuth.sign(auth.claims(ANA, c -> {}), "key-1", null, AlgorithmIdentifiers.NONE));
        refused(FakeAuth.sign(auth.claims(ANA, c -> {}), "key-1",
                new HmacKey(auth.key().toJson().getBytes(StandardCharsets.UTF_8)), AlgorithmIdentifiers.HMAC_SHA256));
    }

    @Test
    void nonsenseIsRefused() {
        for (String token : List.of("", "x", "a.b.c", "....", "Bearer")) {
            refused(token);
        }
    }

    @Test
    void aNewSigningKeyIsPickedUpWithoutARestart() {
        AccessTokens eager = new AccessTokens(auth.issuer(), 0, 0);
        eager.user(auth.token(ANA));
        auth.rotateTo("key-2");
        assertEquals(ANA, eager.user(auth.token(ANA)));
    }

    @Test
    void aFloodOfUnknownKeysDoesNotBecomeAFloodOfRequests() {
        tokens.user(auth.token(ANA));
        String stranger = FakeAuth.sign(auth.claims(ANA, c -> {}), FakeAuth.newKey("key-9"),
                AlgorithmIdentifiers.ECDSA_USING_P256_CURVE_AND_SHA256);
        for (int i = 0; i < 20; i++) {
            refused(stranger);
        }
        assertEquals(1, auth.keyRequests.get());
    }

    @Test
    void whenTheKeysCannotBeReadItIsNotThePersonsFault() {
        auth.goDown();
        AccountsUnavailable e = assertThrows(AccountsUnavailable.class, () -> tokens.user(auth.token(ANA)));
        assertTrue(e.getMessage().contains(auth.issuer()), e.getMessage());
    }

    @Test
    void keysAlreadyReadOutliveAnOutage() {
        AccessTokens eager = new AccessTokens(auth.issuer(), 0, 0);
        eager.user(auth.token(ANA));
        auth.goDown();
        assertEquals(ANA, eager.user(auth.token(ANA)));
    }

    @Test
    void anIssuerThatIsNoAddressStopsTheServer() {
        for (String issuer : List.of("mealpal", "ftp://x/auth/v1", "https://", "https://x.supabase.co/auth/v1/")) {
            IllegalStateException e = assertThrows(IllegalStateException.class, () -> new AccessTokens(issuer));
            assertTrue(e.getMessage().contains("mealpal.accounts.issuer"), e.getMessage());
        }
    }
}
