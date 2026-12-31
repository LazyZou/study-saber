package com.adilhanney.saber

import android.content.Context
import android.content.res.AssetManager
import android.util.Log
import org.libreoffice.kit.LibreOfficeKit
import org.libreoffice.kit.Office
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * Offline DOCX -> PDF conversion backed by LibreOfficeKit.
 *
 * Only the arm64-v8a native libraries are bundled. Devices running another ABI
 * fail the library load and callers fall back to plain-text DOCX import.
 *
 * LibreOfficeKit is a process-wide singleton: its runtime is initialized once
 * and document load/save calls are serialized.
 */
object LibreOfficeDocxConverter {
    private const val TAG = "SaberDocxConverter"
    private const val STATE_UNTRIED = 0
    private const val STATE_OK = 1
    private const val STATE_FAILED = 2
    private const val UNPACK_MARKER = ".lokit-unpacked-saber-v4"

    @Volatile
    private var loadState = STATE_UNTRIED

    @Volatile
    private var initialized = false

    private var office: Office? = null

    private fun isAvailable(): Boolean {
        if (loadState == STATE_OK) return true
        if (loadState == STATE_FAILED) return false
        synchronized(this) {
            if (loadState != STATE_UNTRIED) return loadState == STATE_OK
            loadState = try {
                LibreOfficeKit.initializeLibrary()
                STATE_OK
            } catch (t: Throwable) {
                Log.w(TAG, "LibreOfficeKit native libraries are unavailable on this ABI", t)
                STATE_FAILED
            }
            return loadState == STATE_OK
        }
    }

    private fun ensureInitialized(context: Context): Office {
        if (initialized) return checkNotNull(office)
        synchronized(this) {
            if (initialized) return checkNotNull(office)
            if (!isAvailable()) {
                throw IllegalStateException("LibreOfficeKit is only bundled for arm64-v8a")
            }
            val appContext = context.applicationContext
            val dataDir = File(appContext.applicationInfo.dataDir)
            dataDir.mkdirs()
            val marker = File(dataDir, UNPACK_MARKER)
            if (!marker.exists()) {
                val copied = copyAssetDir(appContext.assets, "unpack", dataDir) +
                    copyAssetDir(appContext.assets, "share", File(dataDir, "share")) +
                    copyAssetDir(appContext.assets, "program", File(dataDir, "program"))
                marker.writeText("1")
                Log.i(TAG, "Unpacked $copied LibreOffice runtime files")
            }
            LibreOfficeKit.putenv("SAL_LOG=+WARN+INFO")
            LibreOfficeKit.init(appContext)
            val handle = LibreOfficeKit.getLibreOfficeKitHandle()
                ?: throw IllegalStateException("LibreOfficeKit initialization returned no handle")
            office = Office(handle)
            initialized = true
            return checkNotNull(office)
        }
    }

    /**
     * Converts DOCX bytes to PDF bytes. Throws on unsupported ABI, corrupt input,
     * or conversion failure; callers decide whether to fall back to text.
     */
    @Synchronized
    fun convertToPdf(context: Context, docxBytes: ByteArray): ByteArray {
        val engine = ensureInitialized(context)
        val workDir = File(
            context.cacheDir,
            "saber_docx_${System.nanoTime()}",
        )
        if (!workDir.mkdirs()) {
            throw IOException("Unable to create temporary conversion directory")
        }
        try {
            val inputFile = File(workDir, "input.docx")
            val outputFile = File(workDir, "output.pdf")
            inputFile.writeBytes(docxBytes)

            val document = engine.documentLoad(inputFile.absolutePath)
                ?: throw IOException("LibreOffice could not open the document: ${engine.getError()}")
            try {
                document.initializeForRendering()
                document.saveAs(outputFile.absolutePath, "pdf", "")
            } finally {
                runCatching { document.destroy() }
            }

            if (!outputFile.isFile || outputFile.length() <= 0L) {
                throw IOException("LibreOffice did not produce a PDF")
            }
            val pdfBytes = outputFile.readBytes()
            if (pdfBytes.isEmpty()) {
                throw IOException("LibreOffice produced an empty PDF")
            }
            return pdfBytes
        } finally {
            runCatching { workDir.deleteRecursively() }
        }
    }

    private fun copyAssetDir(
        assets: AssetManager,
        path: String,
        target: File,
    ): Int {
        var copied = 0
        val children = assets.list(path) ?: return 0
        for (child in children) {
            val childPath = "$path/$child"
            val destination = File(target, child)
            try {
                assets.open(childPath).use { input ->
                    destination.parentFile?.mkdirs()
                    FileOutputStream(destination).use { output -> input.copyTo(output) }
                }
                copied++
            } catch (_: Exception) {
                copied += copyAssetDir(assets, childPath, destination)
            }
        }
        return copied
    }
}
