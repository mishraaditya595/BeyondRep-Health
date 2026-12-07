package `in`.beyondrep.wear.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import `in`.beyondrep.wear.core.complication.ComplicationSnapshot
import `in`.beyondrep.wear.core.complication.WatchWidgetStrings
import `in`.beyondrep.wear.core.complication.WatchWidgetText
import `in`.beyondrep.wear.core.look.FatigueLevel
import `in`.beyondrep.wear.core.look.WatchLook
import `in`.beyondrep.wear.tiles.TileLayouts

/**
 * Today's muscle groups, one load bar each (the phone's estimate, not a health measurement).
 * Without today's summary it shows the open-the-phone note (port of RecoveryDetailView.swift).
 */
@Composable
fun RecoveryDetailScreen(groups: List<ComplicationSnapshot.Group>?) {
    if (groups == null) {
        NoDataScreen()
        return
    }
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item { BrTitle(WatchWidgetStrings.text(WatchWidgetText.LABEL_RECOVERY)) }
        for (group in groups) {
            item {
                val name = TileLayouts.groupName(group.group)
                val load = group.loadMilli.coerceIn(0, 1000)
                val spoken = WatchLook.recoverySpoken(name, group.loadMilli, group.recovered)
                val barColor = FatigueLevel.of(group.loadMilli, group.recovered)?.let { Palette.fatigue(it) }
                    ?: Palette.secondary
                Surface(Modifier.fillMaxWidth(0.9f), description = spoken, radius = 10) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            BrText(name, size = 11, maxLines = 1)
                            if (group.recovered) BrText("Recovered", color = Palette.secondary, size = 11)
                        }
                        Box(Modifier.fillMaxWidth().height(6.dp).background(Palette.canvas, RoundedCornerShape(3.dp))) {
                            if (load > 0) {
                                Box(
                                    Modifier.fillMaxWidth(load / 1000f).height(6.dp)
                                        .background(barColor, RoundedCornerShape(3.dp)),
                                )
                            }
                        }
                    }
                }
            }
        }
        item {
            BrText(WatchWidgetStrings.text(WatchWidgetText.ESTIMATED_RECOVERY), color = Palette.secondary, size = 11)
        }
    }
}
