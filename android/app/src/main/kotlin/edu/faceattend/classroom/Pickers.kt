package edu.faceattend.classroom

import android.app.Activity
import android.app.AlertDialog
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.content.DialogInterface
import android.text.format.DateFormat
import android.widget.ArrayAdapter
import android.widget.ListView
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/** The system lists, calendar and clock that Android shows for web form fields. */
class Pickers(private val activity: Activity) {
    fun one(labels: List<String>, selected: Int, done: (Any?) -> Unit) {
        var answer: Int? = null
        val list = ListView(activity).apply {
            adapter = ArrayAdapter(activity, android.R.layout.select_dialog_singlechoice, labels)
            choiceMode = ListView.CHOICE_MODE_SINGLE
            isFocusableInTouchMode = true
            if (selected >= 0) {
                setSelection(selected)
                setItemChecked(selected, true)
            }
        }
        val dialog = AlertDialog.Builder(activity).setView(list).create()
        list.setOnItemClickListener { _, _, index, _ ->
            answer = index
            dialog.dismiss()
        }
        dialog.setOnDismissListener { done(answer) }
        dialog.show()
    }

    fun date(value: String, min: String?, max: String?, done: (Any?) -> Unit) {
        val day = runCatching { LocalDate.parse(value) }.getOrElse { LocalDate.now() }
        var answer: String? = null
        val dialog = DatePickerDialog(activity, null, day.year, day.monthValue - 1, day.dayOfMonth)
        fun millis(date: String) = LocalDate.parse(date).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
        min?.let { dialog.datePicker.minDate = millis(it) }
        max?.let { dialog.datePicker.maxDate = millis(it) }
        dialog.setButton(DialogInterface.BUTTON_POSITIVE, "Set") { _, _ ->
            dialog.datePicker.clearFocus()
            answer = dialog.datePicker.run { LocalDate.of(year, month + 1, dayOfMonth) }.toString()
        }
        dialog.finish({ answer = "" }) { done(answer) }
    }

    fun time(value: String, done: (Any?) -> Unit) {
        val time = runCatching { LocalTime.parse(value) }.getOrElse { LocalTime.now() }
        var answer: String? = null
        val dialog = object : TimePickerDialog(activity, { _, hour, minute ->
            answer = "%02d:%02d".format(java.util.Locale.ROOT, hour, minute)
        }, time.hour, time.minute, DateFormat.is24HourFormat(activity)) {}
        dialog.setButton(DialogInterface.BUTTON_POSITIVE, "Set", dialog)
        dialog.finish({ answer = "" }) { done(answer) }
    }

    private fun AlertDialog.finish(clear: () -> Unit, closed: () -> Unit) {
        setButton(DialogInterface.BUTTON_NEGATIVE, context.getString(android.R.string.cancel)) { _, _ -> }
        setButton(DialogInterface.BUTTON_NEUTRAL, "Clear") { _, _ -> clear() }
        setOnDismissListener { closed() }
        show()
    }
}
