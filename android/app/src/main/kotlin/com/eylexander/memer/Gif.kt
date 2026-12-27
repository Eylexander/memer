package com.eylexander.memer

import java.io.Closeable
import java.io.OutputStream
import kotlin.math.abs

/** Writes a looping GIF. Android only reads them. Pixels are 0xRRGGBB, row by row. */
class Gif(private val out: OutputStream, private val width: Int, private val height: Int) : Closeable {
    /** What the reader sees so far: what barely changed is left as it is, which makes the file much smaller. */
    private val seen = IntArray(width * height) { -1 }
    private val indexes = ByteArray(width * height)

    init {
        out.write("GIF89a".toByteArray())
        short(width)
        short(height)
        out.write(byteArrayOf(0x70, 0, 0))
        out.write(byteArrayOf(0x21, 0xFF.toByte(), 11))
        out.write("NETSCAPE2.0".toByteArray())
        out.write(byteArrayOf(3, 1, 0, 0, 0))
    }

    /** [delay] is in hundredths of a second. */
    fun add(pixels: IntArray, delay: Int) {
        val palette = Palette(pixels)
        for (i in pixels.indices) {
            if (seen[i] >= 0 && near(seen[i], pixels[i])) {
                indexes[i] = SAME.toByte()
            } else {
                val color = palette.index(pixels[i])
                indexes[i] = color.toByte()
                seen[i] = palette.colors[color]
            }
        }
        // Keep the frame underneath, with one transparent color.
        out.write(byteArrayOf(0x21, 0xF9.toByte(), 4, 0x05))
        short(delay)
        out.write(byteArrayOf(SAME.toByte(), 0, 0x2C))
        short(0)
        short(0)
        short(width)
        short(height)
        out.write(0x87)
        for (color in palette.colors) {
            out.write(color shr 16)
            out.write(color shr 8)
            out.write(color)
        }
        compress()
    }

    override fun close() {
        out.write(0x3B)
        out.close()
    }

    private fun short(value: Int) {
        out.write(value)
        out.write(value shr 8)
    }

    private fun near(a: Int, b: Int) = abs((a shr 16) - (b shr 16)) < 7 &&
        abs((a shr 8 and 255) - (b shr 8 and 255)) < 7 && abs((a and 255) - (b and 255)) < 7

    /** LZW, as the format wants it: 8-bit pixels, codes of 9 to 12 bits, in blocks of 255 bytes. */
    private fun compress() {
        val block = ByteArray(255)
        var filled = 0
        var bits = 0
        var held = 0
        fun byte(value: Int) {
            block[filled++] = value.toByte()
            if (filled == 255) {
                out.write(255)
                out.write(block)
                filled = 0
            }
        }

        var size = 9
        fun code(value: Int) {
            bits = bits or (value shl held)
            held += size
            while (held >= 8) {
                byte(bits)
                bits = bits ushr 8
                held -= 8
            }
        }

        out.write(8)
        // The code of a known sequence followed by a pixel, or 0.
        val next = ShortArray(4096 * 256)
        var last = END
        code(CLEAR)
        var current = indexes[0].toInt() and 255
        for (i in 1 until indexes.size) {
            val pixel = indexes[i].toInt() and 255
            val key = current shl 8 or pixel
            if (next[key] > 0) {
                current = next[key].toInt()
                continue
            }
            code(current)
            if (last == 4095) {
                code(CLEAR)
                next.fill(0)
                last = END
                size = 9
            } else {
                next[key] = (++last).toShort()
                if (last == 1 shl size) size++
            }
            current = pixel
        }
        code(current)
        code(END)
        if (held > 0) byte(bits)
        if (filled > 0) {
            out.write(filled)
            out.write(block, 0, filled)
        }
        out.write(0)
    }

    private companion object {
        const val SAME = 255
        const val CLEAR = 256
        const val END = 257
    }
}

/** The 255 colors that suit [pixels] best, by median cut on 15-bit colors. */
private class Palette(pixels: IntArray) {
    private val count = IntArray(1 shl 15)
    private val nearest = ByteArray(1 shl 15)
    val colors = IntArray(256)

    private fun cell(color: Int) = (color shr 9 and 0x7C00) or (color shr 6 and 0x3E0) or (color shr 3 and 0x1F)
    fun index(color: Int) = nearest[cell(color)].toInt() and 255

    private inner class Box(val cells: List<Int>) {
        val weight = cells.sumOf { count[it].toLong() }
        val shift = listOf(10, 5, 0).maxBy { range(it) }
        val spread = range(shift)
        private fun range(shift: Int) = cells.maxOf { it shr shift and 31 } - cells.minOf { it shr shift and 31 }

        fun split(): List<Box> {
            val sorted = cells.sortedBy { it shr shift and 31 }
            var sum = 0L
            val middle = sorted.indexOfFirst { sum += count[it]; sum * 2 >= weight }.coerceIn(0, sorted.size - 2)
            return listOf(Box(sorted.subList(0, middle + 1)), Box(sorted.subList(middle + 1, sorted.size)))
        }
    }

    init {
        val sums = Array(3) { LongArray(1 shl 15) }
        for (color in pixels) {
            val cell = cell(color)
            count[cell]++
            for (c in 0..2) sums[c][cell] += (color shr (16 - 8 * c) and 255).toLong()
        }
        val boxes = mutableListOf(Box(count.indices.filter { count[it] > 0 }))
        while (boxes.size < 255) {
            val widest = boxes.filter { it.cells.size > 1 }.maxByOrNull { it.weight * it.spread } ?: break
            boxes.remove(widest)
            boxes += widest.split()
        }
        for ((i, box) in boxes.withIndex()) {
            colors[i] = (0..2).fold(0) { color, c ->
                color shl 8 or (box.cells.sumOf { sums[c][it] } / box.weight).toInt()
            }
            for (cell in box.cells) nearest[cell] = i.toByte()
        }
    }
}
