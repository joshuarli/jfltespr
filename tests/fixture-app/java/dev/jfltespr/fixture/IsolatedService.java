package dev.jfltespr.fixture;

import android.app.Service;
import android.content.Intent;
import android.os.IBinder;
import android.os.Process;
import java.io.FileInputStream;
import java.io.IOException;

public final class IsolatedService extends Service {
    private final IProbe.Stub probe = new IProbe.Stub() {
        @Override
        public int uid() {
            return Process.myUid();
        }

        @Override
        public String openPrivateFile(String path) {
            try (FileInputStream in = new FileInputStream(path)) {
                return "read " + in.read();
            } catch (IOException e) {
                return e.getMessage();
            }
        }
    };

    @Override
    public IBinder onBind(Intent intent) {
        return probe;
    }
}
