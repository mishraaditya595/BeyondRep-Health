package `in`.beyondrep.wear.ui

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.navigation.NavType
import androidx.navigation.navArgument
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.navigation.SwipeDismissableNavHost
import androidx.wear.compose.navigation.composable
import androidx.wear.compose.navigation.rememberSwipeDismissableNavController
import `in`.beyondrep.wear.core.complication.WatchLink
import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.ui.workout.StartTarget
import `in`.beyondrep.wear.ui.workout.SummaryScreen
import `in`.beyondrep.wear.ui.workout.WorkoutActions
import `in`.beyondrep.wear.ui.workout.WorkoutScreen
import `in`.beyondrep.wear.ui.workout.WorkoutUi
import `in`.beyondrep.wear.ui.workout.rememberPermissionGate
import `in`.beyondrep.wear.workout.RunnerState
import kotlinx.coroutines.launch

/** The watch app: Home and Train as two vertical pages, detail screens pushed on top. */
@Composable
fun RootScreen(viewModel: WatchViewModel) {
    val ui by viewModel.ui.collectAsState()
    val runner by viewModel.workout.collectAsState()
    val now by viewModel.now.collectAsState()
    val revision by viewModel.revision.collectAsState()
    val ambient by viewModel.ambient.collectAsState()
    val status by viewModel.summaryStatus.collectAsState()
    val link by viewModel.pendingLink.collectAsState()
    val gate = rememberPermissionGate()
    // Start asks for the sensor permissions first (once); everything else goes straight through.
    val actions = remember(viewModel, gate) {
        object : WorkoutActions by viewModel {
            override fun start(target: StartTarget) = gate.afterPrompt { viewModel.start(target) }
        }
    }
    val activity by viewModel.activity.collectAsState()
    val activityError by viewModel.activityError.collectAsState()
    val routeIncomplete by viewModel.routeIncomplete.collectAsState()
    val context = LocalContext.current
    var pendingLocation by remember { mutableStateOf<(() -> Unit)?>(null) }
    val locationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        val start = pendingLocation
        pendingLocation = null
        start?.invoke()
    }
    val phoneFollower by viewModel.phoneFollower.collectAsState()
    var picker by remember { mutableStateOf(false) }
    var history by remember { mutableStateOf(false) }
    var selectedRoute by remember { mutableStateOf<`in`.beyondrep.wear.core.store.ActivityRow?>(null) }
    var activityNow by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(activity?.id, phoneFollower != null, ambient) {
        while (activity != null || phoneFollower != null) {
            activityNow = System.currentTimeMillis()
            kotlinx.coroutines.delay(if (ambient) 60_000L else 1_000L)
        }
    }
    when {
        activityError != null -> MaterialTheme {
            BlockedScreen(activityError ?: "Activity unavailable", viewModel::dismissActivity)
        }
        activity != null -> MaterialTheme {
            val row = checkNotNull(activity)
            var route by remember(row.id) { mutableStateOf(emptyList<List<`in`.beyondrep.wear.core.activity.RoutePoint>>()) }
            LaunchedEffect(row.id, row.session.phase) {
                if (row.session.phase == `in`.beyondrep.wear.core.activity.ActivityPhase.COMPLETED) route = viewModel.completedRoute(row)
            }
            ActivityRecordingScreen(row, activityNow, viewModel::activityCommand, viewModel::dismissActivity, route, routeIncomplete)
        }
        phoneFollower != null && runner !is RunnerState.Running -> MaterialTheme {
            PhoneFollowerScreen(checkNotNull(phoneFollower), activityNow, viewModel::phoneCommand)
        }
        history && ui is WatchUi.Ready && runner is RunnerState.Idle -> MaterialTheme {
            var rows by remember { mutableStateOf(emptyList<`in`.beyondrep.wear.core.store.ActivityRow>()) }
            var route by remember(selectedRoute?.id) { mutableStateOf(emptyList<List<`in`.beyondrep.wear.core.activity.RoutePoint>>()) }
            LaunchedEffect(revision, selectedRoute?.id) {
                rows = viewModel.activityHistory()
                selectedRoute?.let { row ->
                    if (rows.none { it.id == row.id && it.accountKey == row.accountKey }) selectedRoute = null
                    else route = viewModel.completedRoute(row)
                }
            }
            ActivityHistoryScreen(rows, selectedRoute, route, { selectedRoute = it }, {
                selectedRoute?.let(viewModel::deleteActivityRoute)
                selectedRoute = null
            }, { if (selectedRoute != null) selectedRoute = null else history = false })
        }
        picker && ui is WatchUi.Ready && runner is RunnerState.Idle -> MaterialTheme {
            ActivityPicker({ kind, indoor ->
                picker = false
                gate.afterPrompt {
                    if (!indoor && ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                        pendingLocation = { viewModel.startActivity(kind, indoor) }
                        locationPermission.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
                    } else viewModel.startActivity(kind, indoor)
                }
            }, { picker = false })
        }
        else -> RootContent(ui, 0, WorkoutUi(runner, now, revision, ambient, status), actions,
            onActivity = { picker = true }, onActivityHistory = { history = true },
            link = link, onLinkConsumed = viewModel::consumeLink)
    }
}

@Composable
fun RootContent(
    ui: WatchUi,
    initialPage: Int = 0,
    workout: WorkoutUi = WorkoutUi.IDLE,
    actions: WorkoutActions = WorkoutActions.None,
    onActivity: (() -> Unit)? = null,
    onActivityHistory: (() -> Unit)? = null,
    link: WatchLink? = null,
    onLinkConsumed: () -> Unit = {},
) {
    MaterialTheme {
        Box(Modifier.fillMaxSize().background(Palette.canvas)) {
            val runner = workout.runner
            // A tap from a complication or Tile while a workout or the sign-in screen shows: those stay.
            val browsing = ui is WatchUi.Ready && runner !is RunnerState.Running && runner !is RunnerState.Finished &&
                runner !is RunnerState.Blocked
            if (link != null && !browsing && ui != WatchUi.Loading) LaunchedEffect(link) { onLinkConsumed() }
            when {
                runner is RunnerState.Running -> WorkoutScreen(
                    runner, workout, unit = runner.unit,
                    recent = (ui as? WatchUi.Ready)?.recent.orEmpty(), actions = actions,
                )
                runner is RunnerState.Finished -> SummaryScreen(runner.summary, workout.summaryStatus, actions::dismiss)
                runner is RunnerState.Blocked -> BlockedScreen(runner.reason, actions::dismiss)
                ui == WatchUi.Loading -> Unit
                ui == WatchUi.Unbound -> UnboundScreen()
                ui is WatchUi.Ready -> Browser(ui, initialPage, actions, onActivity, onActivityHistory, link, onLinkConsumed)
            }
        }
    }
}

@Composable
private fun BlockedScreen(reason: String, onOk: () -> Unit) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item { BrText(reason, size = 13, align = TextAlign.Center, modifier = Modifier.fillMaxWidth(0.85f)) }
        item { BrButton("OK", onOk, Modifier.fillMaxWidth(0.85f), prominent = true) }
    }
}

@Composable
private fun Browser(
    ui: WatchUi.Ready, initialPage: Int, actions: WorkoutActions, onActivity: (() -> Unit)?, onActivityHistory: (() -> Unit)?,
    link: WatchLink?, onLinkConsumed: () -> Unit,
) {
    val nav = rememberSwipeDismissableNavController()
    val pager = rememberPagerState(initialPage = initialPage, pageCount = { 2 })
    LaunchedEffect(link) {
        val target = link ?: return@LaunchedEffect
        // The nav host sets its graph when it first composes, which is after this effect runs. A
        // link that arrives with that first frame (a complication tap on a cold start) has to wait
        // for the graph, or its navigation is dropped and the watch stays on the pages.
        var frames = 0
        while (nav.currentDestination == null && frames < 120) {
            withFrameNanos {}
            frames++
        }
        // Every link starts from the pages, so taps never pile up screens.
        nav.popBackStack(Routes.PAGES, inclusive = false)
        when (target) {
            WatchLink.HOME, WatchLink.WORKOUT -> pager.scrollToPage(0)
            WatchLink.TRAIN -> pager.scrollToPage(1)
            WatchLink.TODAY -> nav.navigate(Routes.TODAY)
            WatchLink.ENERGY -> nav.navigate(Routes.READINESS)
            WatchLink.SLEEP -> nav.navigate(Routes.metric(Metric.SLEEP))
            WatchLink.HEART -> nav.navigate(Routes.metric(Metric.RESTING_HR))
            WatchLink.HRV -> nav.navigate(Routes.metric(Metric.HRV))
            WatchLink.STEPS -> nav.navigate(Routes.metric(Metric.STEPS))
            WatchLink.RECOVERY -> nav.navigate(Routes.RECOVERY)
        }
        onLinkConsumed()
    }
    SwipeDismissableNavHost(navController = nav, startDestination = Routes.PAGES) {
        composable(Routes.PAGES) {
            Pages(ui, pager, onOpen = { nav.navigate(it) }, onStart = actions::start, onActivity = onActivity, onActivityHistory = onActivityHistory)
        }
        composable(Routes.READINESS) { ReadinessDetailScreen(ui.glance) }
        composable(Routes.RECOVERY) { RecoveryDetailScreen(ui.recovery) }
        composable(
            "${Routes.METRIC}/{metric}",
            arguments = listOf(navArgument("metric") { type = NavType.StringType }),
        ) { entry ->
            val metric = entry.arguments?.getString("metric")?.let { name -> Metric.entries.firstOrNull { it.name == name } }
            val detail = metric?.let { ui.details[it] }
            when {
                metric == null || detail == null -> NoDataScreen()
                metric == Metric.SLEEP -> SleepDetailScreen(detail)
                metric == Metric.STEPS -> TrendDetailScreen(detail, metric, ChartStyle.BARS)
                else -> TrendDetailScreen(detail, metric, ChartStyle.LINE)
            }
        }
        composable(Routes.SYNC) { SyncScreen(ui.sync, ui.waiting, ui.update) }
        composable(Routes.TODAY) {
            PlanPreviewScreen(ui.previews[null], ui.previews[null]?.let { { actions.start(StartTarget.Today) } })
        }
        composable(
            "${Routes.PLAN}/{id}",
            arguments = listOf(navArgument("id") { type = NavType.StringType }),
        ) { entry ->
            val id = entry.arguments?.getString("id")
            PlanPreviewScreen(ui.previews[id], id?.takeIf { ui.previews[it] != null }?.let { { actions.start(StartTarget.Plan(it)) } })
        }
    }
}

@Composable
private fun Pages(ui: WatchUi.Ready, pager: PagerState, onOpen: (String) -> Unit, onStart: (StartTarget) -> Unit, onActivity: (() -> Unit)?, onActivityHistory: (() -> Unit)?) {
    val scope = rememberCoroutineScope()
    Box(Modifier.fillMaxSize()) {
        VerticalPager(state = pager, modifier = Modifier.fillMaxSize()) { page ->
            if (page == 0) {
                HomeScreen(ui, onOpen = onOpen, onTrain = { scope.launch { pager.animateScrollToPage(1) } })
            } else {
                TrainScreen(
                    ui, onOpenToday = { onOpen(Routes.TODAY) }, onOpenPlan = { onOpen(Routes.plan(it)) },
                    onStart = onStart, onActivity = onActivity, onActivityHistory = onActivityHistory,
                )
            }
        }
        // Two dots at the right edge show which page this is.
        Column(
            Modifier.align(Alignment.CenterEnd).padding(end = 4.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            for (i in 0 until 2) {
                Box(
                    Modifier.size(5.dp).background(
                        if (i == pager.currentPage) Palette.ink else Palette.secondary.copy(alpha = 0.4f), CircleShape,
                    ),
                )
            }
        }
    }
}
