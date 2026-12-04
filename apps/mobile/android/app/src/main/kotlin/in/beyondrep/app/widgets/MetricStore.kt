package `in`.beyondrep.app.widgets

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.state.PreferencesGlanceStateDefinition

/**
 * Where the Metric widget's chosen metric lives: its own Glance preferences state, one key per
 * widget instance. This is the only value Glance state holds (ADR-0024).
 */
object MetricStore {
    val KEY: Preferences.Key<String> = stringPreferencesKey("metric")

    /** Writes [metric] for [appWidgetId] and redraws that widget. */
    suspend fun save(context: Context, appWidgetId: Int, metric: Metric) {
        val glanceId = GlanceAppWidgetManager(context).getGlanceIdBy(appWidgetId)
        updateAppWidgetState(context, PreferencesGlanceStateDefinition, glanceId) {
            it.toMutablePreferences().apply { this[KEY] = metric.key }
        }
        MetricWidget().update(context, glanceId)
    }
}
