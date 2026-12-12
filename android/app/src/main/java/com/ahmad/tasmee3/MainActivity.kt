package com.ahmad.tasmee3

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bars = SystemBarStyle.dark(Color.TRANSPARENT)
        enableEdgeToEdge(bars, bars)
        setContent {
            CompositionLocalProvider(
                LocalLayoutDirection provides LayoutDirection.Rtl,
                LocalContentColor provides Theme.ink,
            ) {
                Box(Modifier.fillMaxSize().background(Theme.bg)) {
                    AnimatedContent(model.reading, label = "screen", transitionSpec = {
                        // The reading comes in from the left, where an Arabic page turns from.
                        val from = if (targetState) -1 else 1
                        slideInHorizontally { it * from } togetherWith slideOutHorizontally { -it * from }
                    }) { reading ->
                        val t = model.current
                        if (reading && t != null) {
                            BackHandler { model.leave() }
                            ReadingScreen(model, t)
                        } else HomeScreen(model)
                    }
                }
            }
        }
    }

    override fun onStop() {
        super.onStop()
        model.speech.stop()
    }
}
