// Tiny JSON reader for macOS, run with: osascript -l JavaScript json-pick.js <tree.json> <mode> [path]
// Uses only what ships with macOS (JavaScript for Automation), so the host needs no Python or Node.
// Modes, both over a Hugging Face tree listing:
//   lookup <path>  one exact path: prints "<sha256>\t<bytes>", or nothing if that path is not there.
//                  Hugging Face lists a large file's SHA-256 as its LFS oid.
//   paths          every .gguf path in the listing, one per line, for an error message.
// There is no search by pattern: download-model.sh asks for the files its pins name, and nothing else.
ObjC.import('Foundation');
function run(argv) {
  var txt = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null).js;
  var data = JSON.parse(txt);
  if (argv[1] === 'lookup') {
    var hits = data.filter(function (f) { return f.type === 'file' && f.path === argv[2]; });
    if (hits.length !== 1) return '';
    var f = hits[0];
    return [f.lfs ? f.lfs.oid : '', f.lfs ? f.lfs.size : f.size].join('\t');
  }
  if (argv[1] === 'paths') {
    return data
      .filter(function (f) { return f.type === 'file' && /\.gguf$/.test(f.path); })
      .map(function (f) { return f.path; })
      .join('\n');
  }
  throw new Error('unknown mode ' + argv[1]);
}
