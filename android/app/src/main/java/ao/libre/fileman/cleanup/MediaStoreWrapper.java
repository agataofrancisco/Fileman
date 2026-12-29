package ao.libre.fileman.cleanup;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.IntentSender;
import android.net.Uri;
import android.provider.MediaStore;
import java.util.List;

/**
 * Wrapper Java para chamar MediaStore.createTrashRequest/createDeleteRequest,
 * evitando problemas de interoperação Kotlin/Java com tipos de plataforma (Uri!).
 *
 * O lançamento do IntentSender também é feito aqui: a sobrecarga de
 * Activity.startIntentSenderForResult é ambígua em Kotlin, mas direta em Java.
 */
public class MediaStoreWrapper {

    public static IntentSender createTrashIntentSender(ContentResolver resolver, List<Uri> uris) {
        android.app.PendingIntent pi = MediaStore.createTrashRequest(resolver, uris, true);
        return pi != null ? pi.getIntentSender() : null;
    }

    public static IntentSender createDeleteIntentSender(ContentResolver resolver, List<Uri> uris) {
        android.app.PendingIntent pi = MediaStore.createDeleteRequest(resolver, uris);
        return pi != null ? pi.getIntentSender() : null;
    }

    public static void startIntentSenderForResult(
            Activity activity,
            IntentSender sender,
            int requestCode
    ) throws IntentSender.SendIntentException {
        activity.startIntentSenderForResult(sender, requestCode, null, 0, 0, 0);
    }
}
