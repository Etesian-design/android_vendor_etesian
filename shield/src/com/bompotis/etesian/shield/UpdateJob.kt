package com.bompotis.etesian.shield

import android.app.job.JobParameters
import android.app.job.JobService

/**
 * Shield's scheduled work: the ad blocking lists once a day while blocking is on, and IP protection's blocklists (as
 * often as chosen) and DB-IP's monthly database while those are on.
 */
class UpdateJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        Thread {
            runCatching { if (IpProtection.isJob(p.jobId)) IpProtection.runJob(this, p.jobId) else Shield.update(this) }
            jobFinished(p, false)
        }.start()
        return true
    }
    override fun onStopJob(p: JobParameters) = true
}
