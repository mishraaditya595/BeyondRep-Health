package `in`.beyondrep.app.widgets

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.widget.LinearLayout
import android.widget.TextView
import `in`.beyondrep.app.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Setup screen of the Metric widget: pick one of the ten metrics. Plain views, no Flutter. */
class MetricConfigActivity : Activity() {
    private var saving = false
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Backing out must leave no widget behind.
        setResult(RESULT_CANCELED)
        val appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Exported: only accept an id that belongs to one of our Metric widgets.
        val provider = AppWidgetManager.getInstance(this).getAppWidgetInfo(appWidgetId)?.provider
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID ||
            provider == null ||
            provider.className != MetricWidgetReceiver::class.java.name ||
            provider.packageName != packageName
        ) {
            finish()
            return
        }
        setContentView(R.layout.activity_metric_config)
        val list = findViewById<LinearLayout>(R.id.metric_list)
        for (metric in Metric.entries) list.addView(row(metric, appWidgetId))
    }

    private fun row(metric: Metric, appWidgetId: Int): TextView {
        val view = TextView(this)
        view.setText(label(metric))
        view.setTextColor(getColor(R.color.widget_ink))
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
        view.gravity = android.view.Gravity.CENTER_VERTICAL
        view.minHeight = dp(48)
        view.setPadding(dp(16), dp(8), dp(16), dp(8))
        val ripple = TypedValue()
        theme.resolveAttribute(android.R.attr.selectableItemBackground, ripple, true)
        view.setBackgroundResource(ripple.resourceId)
        view.isClickable = true
        view.isFocusable = true
        view.setOnClickListener { choose(metric, appWidgetId) }
        return view
    }

    private fun choose(metric: Metric, appWidgetId: Int) {
        if (saving) return
        saving = true
        scope.launch {
            try {
                MetricStore.save(applicationContext, appWidgetId, metric)
                setResult(
                    RESULT_OK,
                    Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Result stays CANCELED. Log the class only, never the message.
                Log.w("MetricConfig", "save failed: ${e.javaClass.simpleName}")
            }
            finish()
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private fun label(metric: Metric): Int = when (metric) {
        Metric.ENERGY -> R.string.widget_metric_energy
        Metric.SLEEP -> R.string.widget_metric_sleep
        Metric.STEPS -> R.string.widget_metric_steps
        Metric.ACTIVE_KCAL -> R.string.widget_metric_active_kcal
        Metric.RESTING_HR -> R.string.widget_metric_resting_hr
        Metric.HRV -> R.string.widget_metric_hrv
        Metric.WEIGHT -> R.string.widget_metric_weight
        Metric.VOLUME -> R.string.widget_metric_volume
        Metric.STREAK -> R.string.widget_metric_streak
        Metric.WORKOUTS_WEEK -> R.string.widget_metric_workouts_week
    }
}
