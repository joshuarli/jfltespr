package dev.jfltespr.fixture;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.FeatureInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Process;
import android.os.RemoteException;
import android.util.Log;
import android.webkit.WebView;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.IOException;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Records what an ordinary app sees, as one JSON line in logcat under the tag {@link #TAG}. */
public final class ProbeActivity extends Activity implements ServiceConnection {
    static final String TAG = "jfltespr-probe";

    private final JSONObject report = new JSONObject();
    private File secret;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            fill();
        } catch (JSONException | IOException | PackageManager.NameNotFoundException e) {
            Log.e(TAG, "probe failed", e);
            finish();
            return;
        }
        TextView view = new TextView(this);
        view.setText(getString(R.string.app_name));
        setContentView(view);
        bindService(new Intent(this, IsolatedService.class), this, Context.BIND_AUTO_CREATE);
    }

    private void fill() throws JSONException, IOException, PackageManager.NameNotFoundException {
        PackageManager packages = getPackageManager();
        PackageInfo self = packages.getPackageInfo(getPackageName(), 0);
        SharedPreferences prefs = getSharedPreferences("probe", MODE_PRIVATE);
        int launches = prefs.getInt("launches", 0) + 1;
        prefs.edit().putInt("launches", launches).commit();

        secret = new File(getFilesDir(), "secret");
        try (FileOutputStream out = new FileOutputStream(secret)) {
            out.write(1);
        }

        TreeSet<String> features = new TreeSet<>();
        for (FeatureInfo feature : packages.getSystemAvailableFeatures()) {
            if (feature.name != null) features.add(feature.name);
        }

        ConnectivityManager connectivity = getSystemService(ConnectivityManager.class);
        Network network = connectivity.getActiveNetwork();
        NetworkCapabilities capabilities =
                network == null ? null : connectivity.getNetworkCapabilities(network);

        report.put("version", self.getLongVersionCode());
        report.put("launches", launches);
        report.put("sdk", Build.VERSION.SDK_INT);
        report.put("abis", new JSONArray(Build.SUPPORTED_ABIS));
        report.put("process_64_bit", Process.is64Bit());
        report.put("uid", Process.myUid());
        report.put("selinux_context", firstLine("/proc/self/attr/current"));
        report.put("debuggable", (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0);
        report.put("webview_provider", webViewProvider());
        report.put("network_validated", capabilities != null
                && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED));
        report.put("features", new JSONArray(features));
    }

    private static Object webViewProvider() {
        PackageInfo provider = WebView.getCurrentWebViewPackage();
        return provider == null ? JSONObject.NULL : provider.packageName;
    }

    private static String firstLine(String path) throws IOException {
        try (BufferedReader reader = new BufferedReader(new FileReader(path))) {
            return reader.readLine().trim().replace("\0", "");
        }
    }

    @Override
    public void onServiceConnected(ComponentName name, IBinder service) {
        IProbe probe = IProbe.Stub.asInterface(service);
        try {
            report.put("isolated_uid", probe.uid());
            report.put("isolated_reads_app_file", probe.openPrivateFile(secret.getPath()));
            Log.i(TAG, report.toString());
        } catch (RemoteException | JSONException e) {
            Log.e(TAG, "probe failed", e);
        }
    }

    @Override
    public void onServiceDisconnected(ComponentName name) {
        Log.e(TAG, "isolated service died");
    }
}
