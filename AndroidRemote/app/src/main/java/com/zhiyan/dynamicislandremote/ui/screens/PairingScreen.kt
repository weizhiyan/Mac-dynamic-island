package com.zhiyan.dynamicislandremote.ui.screens

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.zhiyan.dynamicislandremote.R
import com.zhiyan.dynamicislandremote.data.ConnectionState
import com.zhiyan.dynamicislandremote.data.DiscoveredMac
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface
import java.util.concurrent.Executors

/**
 * First-time pairing screen:
 * - CameraX + ML Kit QR scanner (zero system CA certificate required via TOFU pinning)
 * - Live Bonjour/mDNS discovered Mac list (1-tap select)
 * - Manual IP/Port + 6-char pairing code fallback
 */
@Composable
fun PairingScreen(
    discoveredMacs: List<DiscoveredMac>,
    connectionState: ConnectionState,
    onQrScanned: (String) -> Unit,
    onManualPair: (host: String, port: Int, code: String, macId: String?) -> Unit,
    onRefreshDiscovery: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    var showScanner by remember { mutableStateOf(false) }
    var host by remember { mutableStateOf("") }
    var port by remember { mutableStateOf("17890") }
    var pairCode by remember { mutableStateOf("") }
    var selectedMacId by remember { mutableStateOf<String?>(null) }

    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) showScanner = true
    }

    if (showScanner) {
        QrScannerOverlay(
            onCodeDetected = { raw ->
                showScanner = false
                onQrScanned(raw)
            },
            onClose = { showScanner = false }
        )
        return
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Spacer(modifier = Modifier.height(16.dp))
        Image(
            painter = painterResource(id = R.drawable.app_logo),
            contentDescription = "灵动岛",
            modifier = Modifier
                .size(64.dp)
                .clip(RoundedCornerShape(16.dp))
        )
        Spacer(modifier = Modifier.height(14.dp))
        Text(
            text = "连接你的 Mac 灵动岛",
            color = ObsidianTokens.InkPrimary,
            fontSize = 22.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            text = "配对一次，免装证书、免重复扫码，局域网自动秒连",
            color = ObsidianTokens.InkDim,
            fontSize = 13.sp
        )

        if (connectionState is ConnectionState.Connecting) {
            Spacer(modifier = Modifier.height(14.dp))
            Text(
                text = "正在安全握手：${connectionState.hostLabel}…",
                color = ObsidianTokens.SemanticOk,
                fontSize = 13.sp
            )
        } else if (connectionState is ConnectionState.Error) {
            Spacer(modifier = Modifier.height(14.dp))
            Text(
                text = connectionState.message,
                color = ObsidianTokens.SemanticStop,
                fontSize = 13.sp
            )
        }

        Spacer(modifier = Modifier.height(22.dp))

        // Primary CTA: Scan QR Code
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(54.dp)
                .obsidianSurface(shape = ObsidianTokens.ButtonShape, active = true)
                .clickable {
                    val granted = ContextCompat.checkSelfPermission(
                        context,
                        Manifest.permission.CAMERA
                    ) == PackageManager.PERMISSION_GRANTED
                    if (granted) {
                        showScanner = true
                    } else {
                        cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                    }
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center
        ) {
            Icon(
                imageVector = Icons.Rounded.QrCodeScanner,
                contentDescription = "扫码配对",
                tint = ObsidianTokens.InkPrimary,
                modifier = Modifier.size(20.dp)
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                text = "扫描 Mac 配对二维码",
                color = ObsidianTokens.InkPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold
            )
        }

        Spacer(modifier = Modifier.height(22.dp))

        // Discovered Macs via Bonjour/mDNS
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .obsidianSurface(shape = ObsidianTokens.CardShape)
                .padding(16.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = "局域网发现的 Mac",
                    color = ObsidianTokens.InkMid,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = "刷新",
                    tint = ObsidianTokens.InkDim,
                    modifier = Modifier
                        .size(18.dp)
                        .clickable(onClick = onRefreshDiscovery)
                )
            }
            Spacer(modifier = Modifier.height(10.dp))
            if (discoveredMacs.isEmpty()) {
                Text(
                    text = "正在扫描局域网内的灵动岛服务… 请确保手机与 Mac 在同一 Wi-Fi。",
                    color = ObsidianTokens.InkDim,
                    fontSize = 12.sp
                )
            } else {
                discoveredMacs.forEach { mac ->
                    val isSelected = host == mac.ipAddress && port == mac.port.toString()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 4.dp)
                            .obsidianSurface(shape = RoundedCornerShape(14.dp), active = isSelected)
                            .clickable {
                                host = mac.ipAddress
                                port = mac.port.toString()
                                selectedMacId = mac.macId
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.LaptopMac,
                            contentDescription = null,
                            tint = ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(20.dp)
                        )
                        Spacer(modifier = Modifier.width(10.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = mac.hostName,
                                color = ObsidianTokens.InkPrimary,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium
                            )
                            Text(
                                text = "${mac.ipAddress}:${mac.port}",
                                color = ObsidianTokens.InkDim,
                                fontSize = 11.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(8.dp)
                                .clip(CircleShape)
                                .background(ObsidianTokens.SemanticOk)
                        )
                    }
                }
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Manual 6-digit pairing code fallback
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .obsidianSurface(shape = ObsidianTokens.CardShape)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = "手动配对（输入 6 位配对码）",
                color = ObsidianTokens.InkMid,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold
            )

            val fieldColors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = ObsidianTokens.InkPrimary,
                unfocusedTextColor = ObsidianTokens.InkPrimary,
                focusedBorderColor = ObsidianTokens.ActiveStroke,
                unfocusedBorderColor = ObsidianTokens.RimStroke,
                cursorColor = ObsidianTokens.InkPrimary,
                focusedLabelColor = ObsidianTokens.InkMid,
                unfocusedLabelColor = ObsidianTokens.InkDim
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    value = host,
                    onValueChange = { host = it },
                    label = { Text("Mac IP / 地址") },
                    singleLine = true,
                    colors = fieldColors,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.weight(1.7f)
                )
                OutlinedTextField(
                    value = port,
                    onValueChange = { port = it.filter(Char::isDigit).take(5) },
                    label = { Text("端口") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    colors = fieldColors,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.weight(1f)
                )
            }

            OutlinedTextField(
                value = pairCode,
                onValueChange = { pairCode = it.uppercase().filter(Char::isLetterOrDigit).take(6) },
                label = { Text("6 位配对码") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
                colors = fieldColors,
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth()
            )

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .obsidianSurface(
                        shape = ObsidianTokens.ButtonShape,
                        active = host.isNotBlank() && pairCode.length == 6
                    )
                    .clickable {
                        onManualPair(host, port.toIntOrNull() ?: 17890, pairCode, selectedMacId)
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "立即配对连接",
                    color = ObsidianTokens.InkPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@androidx.annotation.OptIn(androidx.camera.core.ExperimentalGetImage::class)
@Composable
private fun QrScannerOverlay(
    onCodeDetected: (String) -> Unit,
    onClose: () -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val executor = remember { Executors.newSingleThreadExecutor() }
    val scanner = remember { BarcodeScanning.getClient() }
    var handled by remember { mutableStateOf(false) }

    DisposableEffect(Unit) {
        onDispose {
            scanner.close()
            executor.shutdown()
        }
    }

    Box(modifier = Modifier.fillMaxSize().background(Color.Black)) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                val previewView = PreviewView(ctx)
                val future = ProcessCameraProvider.getInstance(ctx)
                future.addListener({
                    val provider = future.get()
                    val preview = Preview.Builder().build().also {
                        it.surfaceProvider = previewView.surfaceProvider
                    }
                    val analysis = ImageAnalysis.Builder()
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                    analysis.setAnalyzer(executor) { imageProxy ->
                        val mediaImage = imageProxy.image
                        if (mediaImage != null && !handled) {
                            val input = InputImage.fromMediaImage(mediaImage, imageProxy.imageInfo.rotationDegrees)
                            scanner.process(input)
                                .addOnSuccessListener { barcodes ->
                                    val hit = barcodes.firstOrNull { !it.rawValue.isNullOrBlank() }?.rawValue
                                    if (hit != null && !handled) {
                                        handled = true
                                        onCodeDetected(hit)
                                    }
                                }
                                .addOnCompleteListener { imageProxy.close() }
                        } else {
                            imageProxy.close()
                        }
                    }
                    runCatching {
                        provider.unbindAll()
                        provider.bindToLifecycle(
                            lifecycleOwner,
                            CameraSelector.DEFAULT_BACK_CAMERA,
                            preview,
                            analysis
                        )
                    }
                }, ContextCompat.getMainExecutor(ctx))
                previewView
            }
        )

        // Minimal viewfinder frame
        Box(
            modifier = Modifier
                .size(236.dp)
                .align(Alignment.Center)
                .border(1.5.dp, Color.White.copy(alpha = 0.72f), RoundedCornerShape(28.dp))
        )

        Text(
            text = "对准 Mac 灵动岛的配对二维码",
            color = Color.White,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            modifier = Modifier
                .align(Alignment.Center)
                .padding(top = 300.dp)
        )

        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(20.dp)
                .size(44.dp)
                .clip(CircleShape)
                .background(Color(0x99000000))
                .clickable(onClick = onClose),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "关闭扫码",
                tint = Color.White,
                modifier = Modifier.size(22.dp)
            )
        }
    }
}
