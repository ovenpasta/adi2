package adi.android;

import android.app.ListActivity;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.ListView;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * The showcase's list of programs. Started with the extra PROGRAM, it goes
 * straight to that one: am start -n APP_ID/adi.android.ProgramsActivity
 * -e program NAME.
 */
public class ProgramsActivity extends ListActivity {
    private final List<String> programs = new ArrayList<>();

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        List<String> titles = new ArrayList<>();
        try (BufferedReader list = new BufferedReader(new InputStreamReader(
                 getAssets().open("programs.txt"), StandardCharsets.UTF_8))) {
            for (String name = list.readLine(); name != null; name = list.readLine()) {
                programs.add(name);
                titles.add(name.replace("_example", "").replace('_', ' '));
            }
        } catch (IOException e) {
            Log.e("adi", "programs.txt: " + e);
        }
        setListAdapter(new ArrayAdapter<>(this, android.R.layout.simple_list_item_1, titles));
        if (state == null) {
            forward(getIntent());
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        forward(intent);
    }

    @Override
    protected void onListItemClick(ListView list, View view, int position, long id) {
        start(programs.get(position));
    }

    private void forward(Intent intent) {
        String name = intent.getStringExtra(AdiActivity.PROGRAM);
        if (name != null) {
            start(name);
        }
    }

    private void start(String name) {
        startActivity(new Intent(this, AdiActivity.class).putExtra(AdiActivity.PROGRAM, name));
    }
}
