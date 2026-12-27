package com.opennutritracker.ont.opennutritracker

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.WeightRecord

/** The one grant writing weights to Health Connect needs (#1639). */
object HealthConnectWeightPermission {

    /**
     * Whether `WRITE_WEIGHT` is held. Asked here rather than through the
     * health plugin for the reason given on
     * [HealthConnectWorkoutReader.hasWorkoutReadPermissions]: the plugin's own
     * check takes the process down when Health Connect refuses the call.
     */
    suspend fun isWriteGranted(context: Context): Boolean =
        HealthConnectClient.getOrCreate(context)
            .permissionController
            .getGrantedPermissions()
            .contains(HealthPermission.getWritePermission(WeightRecord::class))
}
