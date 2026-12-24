package ph.mealpal.server.accounts;

import java.io.IOException;
import java.util.UUID;
import java.util.regex.Pattern;
import org.jose4j.http.Get;
import org.jose4j.jwa.AlgorithmConstraints;
import org.jose4j.jwa.AlgorithmConstraints.ConstraintType;
import org.jose4j.jwk.HttpsJwks;
import org.jose4j.jws.AlgorithmIdentifiers;
import org.jose4j.jwt.MalformedClaimException;
import org.jose4j.jwt.consumer.InvalidJwtException;
import org.jose4j.jwt.consumer.JwtConsumer;
import org.jose4j.jwt.consumer.JwtConsumerBuilder;
import org.jose4j.keys.resolvers.HttpsJwksVerificationKeyResolver;

/**
 * Reads who is calling from a Supabase Auth access token. The token is checked here, against the public
 * keys the issuer publishes, so a call costs no trip to the sign-in service.
 */
public final class AccessTokens implements SignIns {

    /** Supabase's advice: hold the keys no longer than this, so a revoked one stops working. */
    private static final int CACHE_SECONDS = 600;

    /** A token may name any key it likes; an unknown one fetches the keys again at most this often. */
    private static final int REFRESH_MILLIS = 60_000;

    private static final Pattern ISSUER = Pattern.compile("https?://[\\w.-]+(:\\d+)?(/[\\w./-]*[\\w-])?");

    private final String issuer;
    private final JwtConsumer consumer;

    public AccessTokens(String issuer) {
        this(issuer, CACHE_SECONDS, REFRESH_MILLIS);
    }

    AccessTokens(String issuer, int cacheSeconds, int refreshMillis) {
        if (!ISSUER.matcher(issuer).matches()) {
            throw new IllegalStateException("mealpal.accounts.issuer is not a sign-in service's address; it looks like "
                    + "https://<project>.supabase.co/auth/v1, with no slash at the end");
        }
        this.issuer = issuer;
        this.consumer = new JwtConsumerBuilder()
                .setVerificationKeyResolver(new HttpsJwksVerificationKeyResolver(keys(cacheSeconds, refreshMillis)))
                .setJwsAlgorithmConstraints(new AlgorithmConstraints(ConstraintType.PERMIT,
                        AlgorithmIdentifiers.ECDSA_USING_P256_CURVE_AND_SHA256, AlgorithmIdentifiers.RSA_USING_SHA256))
                .setExpectedIssuer(issuer)
                .setExpectedAudience("authenticated")
                .setRequireExpirationTime()
                .setRequireSubject()
                .setAllowedClockSkewInSeconds(30)
                .build();
    }

    private HttpsJwks keys(int cacheSeconds, int refreshMillis) {
        Get get = new Get();
        get.setConnectTimeout(3_000);
        get.setReadTimeout(3_000);
        get.setRetries(1);
        HttpsJwks keys = new HttpsJwks(issuer + "/.well-known/jwks.json");
        keys.setSimpleHttpGet(get);
        keys.setDefaultCacheDuration(cacheSeconds);
        keys.setRefreshReprieveThreshold(refreshMillis);
        // The sign-in service being down does not sign anyone out.
        keys.setRetainCacheOnErrorDuration(60);
        return keys;
    }

    /** No failure repeats the token: it is as good as a password until it expires. */
    @Override
    public UUID user(String token) {
        try {
            return UUID.fromString(consumer.processToClaims(token).getSubject());
        } catch (InvalidJwtException e) {
            for (Throwable cause = e; cause != null; cause = cause.getCause()) {
                if (cause instanceof IOException) {
                    throw new AccountsUnavailable("Could not read the keys of " + issuer + ": " + cause.getMessage(), null);
                }
            }
            throw new InvalidToken(e.hasExpired() ? "The sign-in has expired." : "The sign-in is not valid.");
        } catch (MalformedClaimException | IllegalArgumentException e) {
            throw new InvalidToken("The sign-in is not valid.");
        }
    }
}
