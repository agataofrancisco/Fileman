package ao.libre.fileman.cleanup;

import android.content.ContentResolver;
import android.content.IntentSender;
import android.net.Uri;
import android.provider.MediaStore;
import java.util.List;

/**
 * Wrapper Java para chamar MediaStore.createTrashRequest/createDeleteRequest,
 * evitando problemas de interoperação Kotlin/Java com tipos de plataforma (Uri!).
 */
public class MediaStoreWrapper {

    public static IntentSender createTrashIntentSender(ContentResolver resolver, List<Uri> uris) {
        android.app.PendingIntent pi = MediaStore.createTrashRequest(resolver, uris);
        return pi != null ? pi.getIntentSender() : null;
    }

    public static IntentSender createDeleteIntentSender(ContentResolver resolver, List<Uri> uris) {
        android.app.PendingIntent pi = MediaStore.createDeleteRequest(resolver, uris);
        return pi != null ? pi.getIntentSender() : null;
    }
}
