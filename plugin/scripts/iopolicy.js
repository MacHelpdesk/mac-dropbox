// iopolicy.js — prints whether this process may make File Provider download a file.
//
// Runs under the JavaScript engine that ships with macOS:
//   osascript -l JavaScript iopolicy.js
//
// Prints one word, the process-scope value of the I/O policy
// IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES (sys/resource.h):
//   default  0  follow the system default, which man getiopolicy_np gives as OFF
//   off      1  reading an online-only file fails with EDEADLK, nothing is downloaded
//   on       2  the read is passed to File Provider (whether it completes was not measured)
//   unknown     any other value, or the call could not be made
//
// The policy is inherited from the parent process, so the value printed here is the
// value of the shell that started osascript. OFF is the system default; on macOS 27.3
// a Claude Code shell and a process started by launchd both read off. This script only
// reads the policy; it never sets it. Nothing here writes a file or sends an Apple event.

ObjC.import('Foundation');

var IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES = 3;
var IOPOL_SCOPE_PROCESS = 0;
var NAMES = { 0: 'default', 1: 'off', 2: 'on' };

function write(handle, text) {
  handle.writeData($(text).dataUsingEncoding($.NSUTF8StringEncoding));
}
function out(text) { write($.NSFileHandle.fileHandleWithStandardOutput, text + '\n'); }

function policy() {
  try {
    ObjC.bindFunction('getiopolicy_np', ['int', ['int', 'int']]);
    var value = $.getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS);
    return NAMES.hasOwnProperty(value) ? NAMES[value] : 'unknown';
  } catch (e) {
    return 'unknown';
  }
}

function run() {
  out(policy());
}
