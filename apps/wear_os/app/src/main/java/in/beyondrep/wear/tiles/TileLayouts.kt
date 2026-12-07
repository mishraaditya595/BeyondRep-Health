package `in`.beyondrep.wear.tiles

import android.content.Context
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.ColorBuilders.argb
import androidx.wear.protolayout.DimensionBuilders.dp
import androidx.wear.protolayout.DimensionBuilders.expand
import androidx.wear.protolayout.DimensionBuilders.sp
import androidx.wear.protolayout.DimensionBuilders.wrap
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.LayoutElementBuilders.LayoutElement
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.TypeBuilders
import `in`.beyondrep.wear.WearMainActivity
import `in`.beyondrep.wear.core.complication.ComplicationContent
import `in`.beyondrep.wear.core.complication.ComplicationSnapshot
import `in`.beyondrep.wear.core.complication.ConsistencyTile
import `in`.beyondrep.wear.core.complication.ROUTE_EXTRA
import `in`.beyondrep.wear.core.complication.RecoveryTile
import `in`.beyondrep.wear.core.complication.TodayTile
import `in`.beyondrep.wear.core.complication.TrainingTile
import `in`.beyondrep.wear.core.complication.WatchLink
import `in`.beyondrep.wear.core.complication.WatchWidgetContent
import `in`.beyondrep.wear.core.complication.WatchWidgetStrings
import `in`.beyondrep.wear.core.complication.WatchWidgetText
import `in`.beyondrep.wear.core.look.FatigueLevel
import `in`.beyondrep.wear.core.look.MetricColor
import `in`.beyondrep.wear.core.look.WatchLook

/**
 * ProtoLayout layouts of the four Tiles from the core's `TileContent`. Plain elements only (no
 * animation, no seconds). The whole Tile is one tap target that opens the matching watch screen
 * through an explicit launch of [WearMainActivity] with [ROUTE_EXTRA]; it never starts a workout.
 */
object TileLayouts {
    private val INK = 0xFFF5F3F0.toInt()
    private val SECONDARY = 0xFFB5AA9F.toInt()
    private val SURFACE = 0xFF23211F.toInt()
    private val TRAINING = MetricColor.TRAINING.argb.toInt()
    private val ENERGY = MetricColor.ENERGY.argb.toInt()
    private val SLEEP = MetricColor.SLEEP.argb.toInt()
    private val HEART = MetricColor.HEART.argb.toInt()
    private val ACTIVITY = MetricColor.ACTIVITY.argb.toInt()
    private const val BAR_WIDTH = 96f

    private fun t(key: WatchWidgetText, vararg args: String) = WatchWidgetStrings.text(key, *args)

    fun openApp(context: Context): LayoutElement {
        val open = t(WatchWidgetText.OPEN_APP)
        return root(context, WatchLink.HOME, open, listOf(text(open, 14f, INK, bold = true)))
    }

    fun today(context: Context, tile: TodayTile): LayoutElement {
        val lines = listOf(
            line(tile.next, WatchWidgetText.LABEL_NEXT_WORKOUT) to INK,
            line(tile.energy, WatchWidgetText.LABEL_ENERGY) to tint(tile.energy.short, ENERGY),
            line(tile.sleep, WatchWidgetText.LABEL_SLEEP) to tint(tile.sleep.short, SLEEP),
        ) + listOfNotNull(tile.heartNow?.let { t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_HEART_NOW), it) to HEART })
        return root(
            context, tile.link, lines.joinToString(", ") { it.first },
            lines.mapIndexed { i, (value, color) -> text(value, if (i == 0) 14f else 12f, color, bold = i == 0) },
        )
    }

    fun training(context: Context, tile: TrainingTile): LayoutElement {
        val lines = listOf(
            tile.doneOfTarget,
            t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_TRAINING_TIME), tile.trainingTime),
            t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_VOLUME), tile.volume),
            t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_STREAK), tile.streak),
        )
        val title = t(WatchWidgetText.LABEL_WEEKLY)
        val children = mutableListOf(text(title, 12f, SECONDARY))
        tile.dots?.let { children += dots(it) }
        children += text(lines[0], 14f, tint(tile.doneOfTarget, TRAINING), bold = true)
        lines.drop(1).forEach { children += text(it, 12f, INK) }
        return root(context, tile.link, (listOf(title) + lines).joinToString(", "), children)
    }

    fun recovery(context: Context, tile: RecoveryTile): LayoutElement {
        val title = t(WatchWidgetText.LABEL_RECOVERY)
        val children = mutableListOf(text(title, 12f, SECONDARY))
        val spoken = mutableListOf(title)
        if (tile.groups.isEmpty()) {
            val none = t(WatchWidgetText.NO_RECOVERY)
            children += text(none, 12f, INK)
            spoken += none
        } else {
            for (group in tile.groups) {
                children += groupRow(group)
                spoken += WatchLook.recoverySpoken(groupName(group.group), group.loadMilli, group.recovered)
            }
            children += text(tile.footer, 10f, SECONDARY)
            spoken += tile.footer
        }
        return root(context, tile.link, spoken.joinToString(", "), children)
    }

    fun consistency(context: Context, tile: ConsistencyTile): LayoutElement {
        val streak = t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_STREAK), tile.streak)
        val steps = if (tile.steps == WatchWidgetContent.MISSING) {
            t(WatchWidgetText.JOINED, t(WatchWidgetText.LABEL_STEPS), tile.steps)
        } else {
            t(WatchWidgetText.INLINE_STEPS, tile.steps)
        }
        val children = mutableListOf(text(streak, 14f, tint(tile.streak, TRAINING), bold = true))
        tile.dots?.let { children += dots(it) }
        children += text(steps, 12f, tint(tile.steps, ACTIVITY))
        return root(context, tile.link, "$streak, $steps", children)
    }

    /** "Chest", "Upper back": the group as the phone sent it, underscores as spaces, words capitalized. */
    fun groupName(group: String): String =
        group.replace('_', ' ').split(' ').joinToString(" ") { word -> word.lowercase().replaceFirstChar { it.uppercase() } }

    /** [color] for a shown value; a missing value ("—") is never coloured. */
    private fun tint(value: String, color: Int): Int = if (value == WatchWidgetContent.MISSING) SECONDARY else color

    /** The content's long text, or "Energy · —" when the value is missing (a bare dash says nothing). */
    private fun line(content: ComplicationContent, label: WatchWidgetText): String =
        if (content.long == WatchWidgetContent.MISSING) t(WatchWidgetText.JOINED, t(label), content.long) else content.long

    private fun groupRow(group: ComplicationSnapshot.Group): LayoutElement {
        val load = group.loadMilli.coerceIn(0, 1000)
        val fill = LayoutElementBuilders.Box.Builder()
            .setWidth(dp(BAR_WIDTH * load / 1000f))
            .setHeight(dp(4f))
            .setModifiers(background(FatigueLevel.of(group.loadMilli, group.recovered)?.argb?.toInt() ?: SECONDARY, 2f))
            .build()
        val track = LayoutElementBuilders.Box.Builder()
            .setWidth(dp(BAR_WIDTH))
            .setHeight(dp(4f))
            .setHorizontalAlignment(LayoutElementBuilders.HORIZONTAL_ALIGN_START)
            .setModifiers(background(SURFACE, 2f))
            .addContent(fill)
            .build()
        return LayoutElementBuilders.Column.Builder()
            .setWidth(wrap())
            .setHorizontalAlignment(LayoutElementBuilders.HORIZONTAL_ALIGN_START)
            .addContent(text(groupName(group.group), 10f, INK))
            .addContent(track)
            .build()
    }

    /** One dot per day of this week, Sunday first: filled when a workout was done that day. */
    private fun dots(counts: List<Int>): LayoutElement {
        val row = LayoutElementBuilders.Row.Builder().setWidth(wrap()).setHeight(wrap())
        counts.forEachIndexed { i, count ->
            if (i > 0) row.addContent(LayoutElementBuilders.Spacer.Builder().setWidth(dp(4f)).build())
            row.addContent(
                LayoutElementBuilders.Box.Builder()
                    .setWidth(dp(8f)).setHeight(dp(8f))
                    .setModifiers(background(if (count > 0) TRAINING else SURFACE, 4f))
                    .build(),
            )
        }
        return row.build()
    }

    private fun background(color: Int, radius: Float) = ModifiersBuilders.Modifiers.Builder()
        .setBackground(
            ModifiersBuilders.Background.Builder()
                .setColor(argb(color))
                .setCorner(ModifiersBuilders.Corner.Builder().setRadius(dp(radius)).build())
                .build(),
        )
        .build()

    private fun text(value: String, size: Float, color: Int, bold: Boolean = false): LayoutElement {
        val style = LayoutElementBuilders.FontStyle.Builder().setSize(sp(size)).setColor(argb(color))
        if (bold) style.setWeight(LayoutElementBuilders.FONT_WEIGHT_BOLD)
        return LayoutElementBuilders.Text.Builder()
            .setText(value)
            .setFontStyle(style.build())
            .setMaxLines(TypeBuilders.Int32Prop.Builder().setValue(2).build())
            .setMultilineAlignment(LayoutElementBuilders.TEXT_ALIGN_CENTER)
            .build()
    }

    /** The full-screen tap target: [children] stacked and centred, spoken as [description]. */
    private fun root(context: Context, link: WatchLink, description: String, children: List<LayoutElement>): LayoutElement {
        val column = LayoutElementBuilders.Column.Builder()
            .setWidth(wrap())
            .setHeight(wrap())
            .setHorizontalAlignment(LayoutElementBuilders.HORIZONTAL_ALIGN_CENTER)
        children.forEachIndexed { i, child ->
            if (i > 0) column.addContent(LayoutElementBuilders.Spacer.Builder().setHeight(dp(4f)).build())
            column.addContent(child)
        }
        return LayoutElementBuilders.Box.Builder()
            .setWidth(expand())
            .setHeight(expand())
            .setHorizontalAlignment(LayoutElementBuilders.HORIZONTAL_ALIGN_CENTER)
            .setVerticalAlignment(LayoutElementBuilders.VERTICAL_ALIGN_CENTER)
            .setModifiers(
                ModifiersBuilders.Modifiers.Builder()
                    .setClickable(
                        ModifiersBuilders.Clickable.Builder()
                            .setId(link.route)
                            .setOnClick(launch(context, link))
                            .build(),
                    )
                    .setSemantics(ModifiersBuilders.Semantics.Builder().setContentDescription(description).build())
                    .build(),
            )
            .addContent(column.build())
            .build()
    }

    private fun launch(context: Context, link: WatchLink) = ActionBuilders.LaunchAction.Builder()
        .setAndroidActivity(
            ActionBuilders.AndroidActivity.Builder()
                .setPackageName(context.packageName)
                .setClassName(WearMainActivity::class.java.name)
                .addKeyToExtraMapping(ROUTE_EXTRA, ActionBuilders.AndroidStringExtra.Builder().setValue(link.route).build())
                .build(),
        )
        .build()
}
