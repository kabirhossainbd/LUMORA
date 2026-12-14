package com.example.lumora

import com.example.lumora.camera.LumoraCameraChannel
import org.junit.Assert.assertEquals
import org.junit.Test

class CameraContractTest {
    @Test
    fun contractConstantsMatchV1() {
        assertEquals("com.lumora.camera/v1", LumoraCameraChannel.CHANNEL_NAME)
        assertEquals("1.0.0", LumoraCameraChannel.CONTRACT_VERSION)
    }
}
