package com.qunsheng.billstead

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.qunsheng.billstead.ui.*

class MainActivity : ComponentActivity() {
    private val model by viewModels<BillsteadModel>()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { BillsteadApp(this,model) }
    }
    override fun onStop() {
        model.stopWatchingPrints()
        super.onStop()
    }
    override fun onResume() {
        super.onResume()
        model.resume(this)
    }
}
