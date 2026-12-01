// iopolicy.js — prints whether this process may make File Provider download a file.
//
// Runs under the JavaScript engine that ships with macOS:
//   osascript -l JavaScript iopolicy.js
//
// Prints one word, the process-scope value of the I/O policy
// IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES (sys/resource.h):
//   default  0  the system decides (online-only files are downloaded when read)
//   off      1  reading an online-only file fails with EDEADLK, nothing is downloaded
//   on       2  reading an online-only file downloads it
//   unknown     any other value, or the call could not be made
//
// The policy is inherited from the parent process, so the value printed here is the
// value of the shell that started osascript. This script only reads the policy; it
// never sets it. Nothing here writes a file or sends an Apple event.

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
