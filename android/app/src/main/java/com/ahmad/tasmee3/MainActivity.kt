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
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            // A day of sorrow is dark, whatever look was chosen.
            val light = if (model.occasionToday?.kind == "sorrow") false else when (model.settings.look) { 1 -> true; 2 -> false; else -> !isSystemInDarkTheme() }
            LaunchedEffect(light, model.opening) {
                Theme.light = light
                val bars = if (light && !model.opening) SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT) else SystemBarStyle.dark(Color.TRANSPARENT)
                enableEdgeToEdge(bars, bars)
            }
            CompositionLocalProvider(
                LocalLayoutDirection provides LayoutDirection.Rtl,
                LocalContentColor provides Theme.ink,
            ) {
                Box(Modifier.fillMaxSize().background(Theme.bg)) {
                    AnimatedContent(model.screen, label = "screen", transitionSpec = {
                        if (maxOf(initialState, targetState) <= Screen.READING) {
                            // The reading comes in from the left, where an Arabic page turns from.
                            val from = if (targetState == Screen.READING) -1 else 1
                            slideInHorizontally { it * from } togetherWith slideOutHorizontally { -it * from }
                        } else if (targetState > Screen.READING) {
                            slideInVertically { it / 6 } + fadeIn() togetherWith fadeOut()
                        } else {
                            fadeIn() togetherWith slideOutVertically { it / 6 } + fadeOut()
                        }
                    }) { screen ->
                        val t = model.current
                        // The test is kept while it slides away, after the model has let it go.
                        val quiz = remember { model.quiz }
                        when {
                            screen == Screen.READING && t != null -> {
                                BackHandler { model.leave() }
                                ReadingScreen(model, t)
                            }
                            screen == Screen.HOME || screen == Screen.READING -> HomeScreen(model)
                            else -> {
                                BackHandler { if (screen == Screen.ACCOUNT) model.show(Screen.SETTINGS) else model.close() }
                                when (screen) {
                                    Screen.SETTINGS -> SettingsScreen(model)
                                    Screen.ACCOUNT -> AccountScreen(model)
                                    Screen.ADD -> AddTextScreen(model)
                                    Screen.RESULT -> ResultScreen(model)
                                    else -> if (quiz != null) QuizScreen(model, quiz)
                                }
                            }
                        }
                    }
                    if (!model.opening) { Celebration(model); Tours(model) }
                    if (model.opening) Opening { model.opening = false }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        model.today = java.time.LocalDate.now()
        model.remind()
        model.outbox.flush()
        model.checkCatalog()
        model.account.sync()
    }

    override fun onStop() {
        super.onStop()
        model.speech.stop()
        model.account.sync()
    }
}
