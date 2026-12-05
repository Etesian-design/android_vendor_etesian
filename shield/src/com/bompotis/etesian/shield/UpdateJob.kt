package com.bompotis.etesian.shield

import android.app.job.JobParameters
import android.app.job.JobService

/** Once a day while blocking is on: fetches the chosen lists again and rewrites the blocklist. */
class UpdateJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        Thread { runCatching { Shield.update(this) }; jobFinished(p, false) }.start()
        return true
    }
    override fun onStopJob(p: JobParameters) = true
}
