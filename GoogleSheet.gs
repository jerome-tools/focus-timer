/**
 * Focus Timer → Google Sheet
 *
 * Setup (one time):
 *   1. Create a Google Sheet, then choose Extensions → Apps Script.
 *   2. Delete what's there, paste this whole file, and click Save.
 *   3. Deploy → New deployment → type "Web app".
 *      Execute as: Me.  Who has access: Anyone.  Click Deploy and allow access.
 *   4. Copy the Web app URL (ends in /exec).
 *   5. Right-click the timer in your menu bar → Connect Google Sheet… → paste it.
 */
const HEADERS = ['Day', 'Date', 'Time worked', 'Tasks done', 'Breaks', 'Break time', 'Side quest time', 'Off time'];

function doPost(e) {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  const data = JSON.parse(e.postData.contents);

  if (!data.ping) {
    const lock = LockService.getScriptLock();
    lock.waitLock(10000);
    try {
      addDay(ss.getSheets()[0], data);
    } finally {
      lock.releaseLock();
    }
  }

  return ContentService.createTextOutput(JSON.stringify({ ok: true, sheet: ss.getUrl() }))
    .setMimeType(ContentService.MimeType.JSON);
}

function addDay(sheet, d) {
  if (sheet.getLastRow() === 0) sheet.appendRow(HEADERS);
  sheet.getRange(1, 1, 1, HEADERS.length).setValues([HEADERS]).setFontWeight('bold');
  sheet.setFrozenRows(1);

  const duration = seconds => seconds / 86400; // Sheets stores durations as fractions of a day
  sheet.appendRow([
    'Day ' + sheet.getLastRow(),
    new Date(d.date),
    duration(d.worked),
    d.tasks,
    d.breaks,
    duration(d.breakTime),
    duration(d.sideQuest || 0),
    duration(d.offTime),
  ]);

  const row = sheet.getLastRow();
  sheet.getRange(row, 2).setNumberFormat('ddd d mmm yyyy');
  [3, 6, 7, 8].forEach(col => sheet.getRange(row, col).setNumberFormat('[h]:mm:ss'));
}
