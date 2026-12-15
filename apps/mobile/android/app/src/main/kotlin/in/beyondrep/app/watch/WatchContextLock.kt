package `in`.beyondrep.app.watch

import kotlinx.coroutines.sync.Mutex

/**
 * Orders every write of `/beyondrep/context/` items inside the app process: Dart's
 * `updateContext` through [in.beyondrep.app.WearLinkBridge] and [WatchHealthWorker]'s refresh,
 * so the worker never puts back a health item Dart just replaced or deleted.
 */
object WatchContextLock {
    val mutex = Mutex()
}
