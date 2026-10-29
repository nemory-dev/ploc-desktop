package dev.nemory.ploc.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val colors = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xFFD9E3EC), onPrimary = Color(0xFF18232D))
                else lightColorScheme(primary = Color(0xFF233747), onPrimary = Color.White, background = Color(0xFFFAFAF8), surface = Color(0xFFFAFAF8))
            MaterialTheme(colorScheme = colors) {
                val context = LocalContext.current
                val factory = remember { viewModelFactory { initializer {
                    WorkspaceViewModel(context.applicationContext, context.assets.open("client-state.json").use { it.readBytes() })
                } } }
                val model: WorkspaceViewModel = viewModel(factory = factory)
                val state by model.state.collectAsStateWithLifecycle()
                val owner = LocalLifecycleOwner.current
                DisposableEffect(owner, model) {
                    val observer = LifecycleEventObserver { _, event ->
                        when (event) {
                            Lifecycle.Event.ON_START -> model.onStart()
                            Lifecycle.Event.ON_STOP -> model.disconnect()
                            else -> Unit
                        }
                    }
                    owner.lifecycle.addObserver(observer)
                    onDispose { owner.lifecycle.removeObserver(observer) }
                }
                WorkspaceScreen(state, model)
            }
        }
    }
}
