import java.io.OutputStream;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.jar.JarFile;
import java.util.regex.Pattern;

/** JarFile validates an entry when its stream reaches EOF. Reject missing or extra signers too. */
final class VerifyBundle {
    public static void main(String[] args) throws Exception {
        var digest = MessageDigest.getInstance("SHA-256");
        var signature = Pattern.compile("META-INF/(?:MANIFEST\\.MF|[^/]+\\.(?:SF|RSA|DSA|EC))", Pattern.CASE_INSENSITIVE);
        int verified = 0;
        try (var jar = new JarFile(Path.of(args[0]).toFile(), true)) {
            var entries = jar.entries();
            while (entries.hasMoreElements()) {
                var entry = entries.nextElement();
                if (entry.isDirectory() || signature.matcher(entry.getName()).matches()) continue;
                try (var stream = jar.getInputStream(entry)) {
                    stream.transferTo(OutputStream.nullOutputStream());
                }
                var signers = entry.getCodeSigners();
                if (signers == null || signers.length != 1) {
                    throw new SecurityException("Expected one signer for every bundle entry.");
                }
                var cert = signers[0].getSignerCertPath().getCertificates().get(0);
                if (!HexFormat.of().formatHex(digest.digest(cert.getEncoded())).equals(args[1])) {
                    throw new SecurityException("The bundle signer does not match the release certificate.");
                }
                verified++;
            }
        }
        if (verified == 0) throw new SecurityException("No signed entries in the bundle.");
    }
}
