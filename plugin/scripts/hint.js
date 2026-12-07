// hint.js — decides whether a hook input calls for a hint. Called by skill-hint.sh.
//
// Runs under the JavaScript engine that ships with macOS:
//   osascript -l JavaScript hint.js MODE HOME      (hook input JSON on stdin)
//
// Prints one line: VERDICT SESSION
//   VERDICT  none        nothing to say
//            hint-fix    a prompt reports Dropbox stuck or not syncing
//            hint-prime  a prompt names Dropbox without a stuck term
//            hint-use    a Bash command reads, copies, moves or archives in a Dropbox folder
//                        (also through a symbolic link into one)
//            hint-cwd    a prompt that does not name Dropbox is sent from a Dropbox folder
//            hint-soft   a Bash command without a listed verb names or runs in a Dropbox
//                        folder, or a Read names a file in one
//            using-fix   the session is already using the dropbox-fix skill
//            using-use   the session is already using the dropbox-use skill
//   SESSION  the session id when it is safe as a file name, otherwise "-"
//
// Only decoded fields are matched: `prompt` and `cwd` in prompt mode; `tool_input.command`
// and `cwd` in bash mode; `tool_input.file_path` in read mode. The input also carries transcript_path and a command description,
// which can contain the word Dropbox and must not count.
// Nothing here writes a file or sends an Apple event. Syntax stays ES5.

ObjC.import('Foundation');

// The closed lists. Adding an entry changes when the plugin interrupts a session; update
// the spec (skill-trigger-hooks), the tests and the README section in the same change.
var STUCK_TERMS = [
  /卡住/, /卡在/, /卡了/,
  /不同步/, /沒同步/, /沒有同步/, /沒在同步/, /無法同步/, /不能同步/, /同步不了/, /同步失敗/, /同步中/,
  /不動(?!產)/, /怪怪的/,
  /吃.{0,6}cpu/i, /high\s+cpu/i,
  /not\s+sync/i, /n['’]t\s+sync/i, /stopped\s+syncing/i, /out\s+of\s+sync/i,
  /sync(ing)?\s+(issue|problem|error)/i, /stuck/i
];
var VERBS = ['cp', 'mv', 'rsync', 'ditto', 'tar', 'zip',
  'cat', 'head', 'tail', 'less', 'more', 'pdftotext', 'pdfinfo', 'textutil', 'unzip', 'shasum', 'md5'];
var MAX_LINK_WORDS = 32;
var MAX_LINK_COMMAND = 8192;
var USE_SUBCOMMANDS = ['local-status', 'download'];
var SESSION_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;

function out(text) {
  $.NSFileHandle.fileHandleWithStandardOutput.writeData($(text + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
}

function readStdin() {
  var data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  var text = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
  return typeof text === 'string' ? text : '';
}

function escapeRegExp(text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function promptVerdict(prompt, cwd, home) {
  var slash = /^\s*\/(mac-dropbox:|mac-dropbox-fix:)?dropbox-(fix|use)(\s|$)/.exec(prompt);
  var i;
  if (slash) { return 'using-' + slash[2]; }
  if (!/dropbox/i.test(prompt)) { return pathInDropbox(cwd, home) ? 'hint-cwd' : 'none'; }
  for (i = 0; i < STUCK_TERMS.length; i++) {
    if (STUCK_TERMS[i].test(prompt)) { return 'hint-fix'; }
  }
  return 'hint-prime';
}

// A verb counts at a command position: at the start, or after whitespace, a separator,
// an opening parenthesis, a backquote or a quote. An absolute path and a backslash may stand
// in front of it there, so /bin/cp and \cp count. A quoted absolute path to the program,
// such as "/bin/cp", counts too; a quoted bare word such as "cat" does not, since it is
// usually an argument. scp does not count, and neither does the last segment of ~/Dropbox/tar.
function hasVerb(command) {
  var verbs = '(' + VERBS.join('|') + ')';
  var plain = new RegExp('(^|[\\s;&|(`"\'])\\\\?(/[^\\s;&|()`"\']*/)?' + verbs + '(\\s|$)');
  var quoted = new RegExp('(^|[\\s;&|(`])(["\'])/([^\\s;&|()`"\']*/)?' + verbs + '\\2(\\s|$)');
  return plain.test(command) || quoted.test(command);
}

// A Dropbox path form ends at a slash, whitespace, a quote, a shell separator, a wildcard,
// or the end. Letter case does not matter: the home volume is usually case-insensitive.
function namesDropbox(command, home) {
  var after = '(/|\\s|["\']|[;)|&<>`*?[]|$)';
  var forms = ['~/Dropbox', '\\$HOME/Dropbox', '\\$\\{HOME\\}/Dropbox'];
  var i;
  if (command.toLowerCase().indexOf('library/cloudstorage/dropbox') !== -1) { return true; }
  if (home) { forms.push(escapeRegExp(home) + '/Dropbox'); }
  for (i = 0; i < forms.length; i++) {
    if (new RegExp(forms[i] + after, 'i').test(command)) { return true; }
  }
  return false;
}

function insideDropbox(cwd, home) {
  if (!cwd) { return false; }
  var low = cwd.toLowerCase(), root;
  if (low.indexOf('library/cloudstorage/dropbox') !== -1) { return true; }
  if (!home) { return false; }
  root = (home + '/Dropbox').toLowerCase();
  return low === root || low.indexOf(root + '/') === 0;
}

// Whether a path that is not part of a command (the cwd, or the file a Read names) is in a
// Dropbox folder, as written or through a symbolic link.
function pathInDropbox(path, home) {
  return insideDropbox(path, home) || (!!path && reachesDropbox(path, home));
}

// Whether the command runs the plugin's own script, and for which skill. Running means the
// script is the program at the start of the command or after ; & | ( a backquote or a line
// break, optionally after environment assignments and a shell name. The path is unquoted,
// or quoted (then it may contain spaces). A path assigned to a variable counts too: when
// the same command runs that variable, the subcommand after it decides the skill. The name
// as an argument of another program (a file being archived, say) does not count.
function ownScript(command) {
  var position = '(?:^|[;&|(`\\n])\\s*';
  var token = '(?:"[^"]*dropbox-fix\\.sh"|\'[^\']*dropbox-fix\\.sh\'|[^\\s"\'=;&|()`]*dropbox-fix\\.sh)';
  var sub = '(?:[ \\t]+([a-z-]+))?';
  var end = '(?=\\s|$|[;&|)])';
  var env = '(?:[A-Za-z_][A-Za-z0-9_]*=[^\\s;&|]*\\s+)*';
  var shell = '(?:(?:/bin/)?(?:ba|z)?sh\\s+)?';
  var skillOf = function (match) { return USE_SUBCOMMANDS.indexOf(match[1]) !== -1 ? 'using-use' : 'using-fix'; };
  var ran = new RegExp(position + env + shell + token + sub + end).exec(command);
  var viaC = new RegExp(position + env + '(?:/bin/)?(?:ba|z)?sh\\s+-c\\s+["\']\\s*[^\\s"\'=;&|()`]*dropbox-fix\\.sh' + sub + '(?=\\s|$|[;&|)"\'])').exec(command);
  var assigned, viaName;
  if (ran) { return skillOf(ran); }
  if (viaC) { return skillOf(viaC); }
  assigned = new RegExp(position + '([A-Za-z_][A-Za-z0-9_]*)=' + token + end).exec(command);
  if (!assigned) { return ''; }
  viaName = new RegExp(position + env + shell + '"?\\$\\{?' + assigned[1] + '\\}?"?' + sub + end).exec(command);
  return viaName ? skillOf(viaName) : 'using-fix';
}

var DOTDOT = /(^|\/)\.\.(\/|$)/;
var MAX_LINK_HOPS = 16;

// Whether a path under the home directory reaches a Dropbox folder through symbolic links.
// The command has not been approved yet, so the target of a link is never looked up: each
// component after the home directory is read as a link (readlink). A link target is walked
// the same way: a relative target continues from the directory holding the link, an
// absolute target must be the home directory or lie under it, and a `..` component drops
// the last component resolved so far (that path holds no links, so this is what the kernel
// does). The walk ends without counting when it would leave the home directory or follow
// more than MAX_LINK_HOPS links. Looking a target up could mount a network share, wake a
// disk, or block on a stuck File Provider domain. Nothing under Library/CloudStorage is read
// as a link: inside a Dropbox folder the rest of the path is walked without reading links (so
// `..` can still take it back out), and another provider's folder ends the walk. The path
// counts when the walk ends inside a Dropbox folder.
function reachesDropbox(path, home) {
  var fm = $.NSFileManager.defaultManager;
  var cur = home;
  var hops = 0;
  // compared in lower case: the home volume is usually case-insensitive
  var cloud = (home + '/Library/CloudStorage').toLowerCase();
  var dropboxRoot = cloud + '/dropbox';
  var rest, comp, next, target;
  if (!home || path.indexOf(home + '/') !== 0 || DOTDOT.test(path)) { return false; }
  rest = path.substring(home.length + 1).split('/');
  while (rest.length > 0) {
    comp = rest.shift();
    if (comp === '' || comp === '.') { continue; }
    if (comp === '..') {
      if (cur === home) { return false; }
      cur = cur.substring(0, cur.lastIndexOf('/'));
      continue;
    }
    next = cur + '/' + comp;
    // Nothing under Library/CloudStorage is read as a link: inside a Dropbox folder the walk
    // goes on without reading links, and another provider ends it.
    if (next.toLowerCase().indexOf(cloud + '/') === 0) {
      if (next.toLowerCase().indexOf(dropboxRoot) !== 0) { return false; }
      cur = next;
      continue;
    }
    target = fm.destinationOfSymbolicLinkAtPathError(next, $());
    if (target.isNil()) { cur = next; continue; }
    hops += 1;
    if (hops > MAX_LINK_HOPS) { return false; }
    target = ObjC.unwrap(target);
    if (target.charAt(0) === '/') {
      if (target !== home && target.indexOf(home + '/') !== 0) { return false; }
      rest = target.substring(home.length + 1).split('/').concat(rest);
      cur = home;
    } else {
      rest = target.split('/').concat(rest);
    }
  }
  return cur.toLowerCase().indexOf(dropboxRoot) === 0;
}

// Whether a word of the command that contains a slash, or the cwd, reaches a Dropbox
// folder once symbolic links are resolved. Only the first MAX_LINK_WORDS words are looked at,
// and only paths under the home directory (see reachesDropbox).
function linkedIntoDropbox(command, cwd, home) {
  var words, i, w, path;
  if (cwd && reachesDropbox(cwd, home)) { return true; }
  // The word regex backtracks on a long word without a slash; a command this long is not
  // looked at for links.
  if (command.length > MAX_LINK_COMMAND) { return false; }
  words = command.match(/[^\s;&|()`"'<>=]*\/[^\s;&|()`"'<>]*/g) || [];
  for (i = 0; i < words.length && i < MAX_LINK_WORDS; i++) {
    w = words[i];
    if (w.indexOf('~/') === 0) {
      if (!home) { continue; }
      path = home + w.substring(1);
    } else if (w.indexOf('$HOME/') === 0 || w.indexOf('${HOME}/') === 0) {
      if (!home) { continue; }
      path = home + w.substring(w.indexOf('/'));
    } else if (w.charAt(0) === '/') {
      path = w;
    } else if (w.charAt(0) === '$' || !cwd) {
      continue;
    } else {
      path = cwd + '/' + w;
    }
    if (reachesDropbox(path, home)) { return true; }
  }
  return false;
}

function bashVerdict(command, cwd, home) {
  var own = ownScript(command);
  if (own) { return own; }
  if (!namesDropbox(command, home) && !insideDropbox(cwd, home) &&
      !linkedIntoDropbox(command, cwd, home)) { return 'none'; }
  return hasVerb(command) ? 'hint-use' : 'hint-soft';
}

function run(argv) {
  var mode = argv[0];
  var home = argv[1] || '';
  var verdict = 'none';
  var session = '-';
  var input;
  try {
    input = JSON.parse(readStdin());
  } catch (e) {
    out('none -');
    return;
  }
  if (input === null || typeof input !== 'object') { out('none -'); return; }
  if (typeof input.session_id === 'string' && SESSION_PATTERN.test(input.session_id)) {
    session = input.session_id;
  }
  if (mode === 'prompt') {
    if (typeof input.prompt === 'string') {
      verdict = promptVerdict(input.prompt, typeof input.cwd === 'string' ? input.cwd : '', home);
    }
  } else if (mode === 'bash') {
    if (input.tool_input && typeof input.tool_input.command === 'string') {
      verdict = bashVerdict(input.tool_input.command, typeof input.cwd === 'string' ? input.cwd : '', home);
    }
  } else if (mode === 'read') {
    if (input.tool_input && typeof input.tool_input.file_path === 'string' &&
        pathInDropbox(input.tool_input.file_path, home)) {
      verdict = 'hint-soft';
    }
  }
  out(verdict + ' ' + session);
}
