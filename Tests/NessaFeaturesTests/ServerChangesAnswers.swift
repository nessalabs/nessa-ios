import Foundation

/// What the server's own code answered for one folder in git: a changed, a binary, a deleted, a
/// too large, a moved and a new file. Taken from nessa-agent 065bbd6b, not written by hand, so the
/// adapter is held to the field names, types and nulls the server really sends.
enum ServerChangesAnswers {
  static let list = #"""
  {"items":[
    {"additions":1,"binary":false,"deletions":1,"largeStamp":null,"newBlob":"672c2052daa2f42e053295a12663b101bd032ad9","oldBlob":"814f4a422927b82f5f8a43f8fab6d3839e3983f2","oldPath":null,"path":"a.txt","status":"modified"},
    {"additions":0,"binary":true,"deletions":0,"largeStamp":null,"newBlob":"8352675d67aed6625ece79af41c27fdb4ee2e867","oldBlob":null,"oldPath":null,"path":"bin.dat","status":"added"},
    {"additions":0,"binary":false,"deletions":1,"largeStamp":null,"newBlob":null,"oldBlob":"b023018cabc396e7692c70bbf5784a93d3f738ab","oldPath":null,"path":"gone.txt","status":"deleted"},
    {"additions":1,"binary":false,"deletions":0,"largeStamp":null,"newBlob":"b1b3379509358d69e86d2e2d32472e3c44be213e","oldBlob":null,"oldPath":null,"path":"large.txt","status":"added"},
    {"additions":0,"binary":false,"deletions":0,"largeStamp":null,"newBlob":"b8cb000a15a7fc5e44750b59e867c859c6050a92","oldBlob":"b8cb000a15a7fc5e44750b59e867c859c6050a92","oldPath":"old.txt","path":"moved.txt","status":"renamed"},
    {"additions":1,"binary":false,"deletions":0,"largeStamp":null,"newBlob":"45a61541bfc14a021aae8b0cf7081d7c6108d569","oldBlob":null,"oldPath":null,"path":"new.txt","status":"added"}
  ],"offset":0,
  "repository":{"baseCommit":"0f17e375016f986e76fdd68fd368257fa5364aec","baseRef":"main","branch":"work","name":"repo"},
  "root":"/tmp/repo","state":"ready",
  "totals":{"additions":3,"deletions":2,"files":6},"truncated":false,"version":"6770aac81869e6c3c9932a51dfb392a3042cc803fcbaa2b91027bf5ded99a69f"}
  """#

  /// By side and path. The server refuses every other side of these files.
  static let sides = #"""
  {
    "old a.txt": {"data":"b25lCnR3bwo=","offset":0,"size":8,"state":"ready"},
    "new a.txt": {"data":"b25lCnp3ZWkK","offset":0,"size":9,"state":"ready"},
    "new bin.dat": {"state":"binary"},
    "old gone.txt": {"data":"YnllCg==","offset":0,"size":4,"state":"ready"},
    "new large.txt": {"limit":524288,"state":"tooLarge"},
    "old moved.txt": {"data":"bDEKbDIKbDMKbDQKbDUK","offset":0,"size":15,"state":"ready"},
    "new moved.txt": {"data":"bDEKbDIKbDMKbDQKbDUK","offset":0,"size":15,"state":"ready"},
    "new new.txt": {"data":"aMOpCg==","offset":0,"size":4,"state":"ready"}
  }
  """#

  static let guide = #"""
  {"guide":{"overview":{"flow":{"unchanged":"A note is read, not run"},"points":["It is short","It is plain text","Nothing else moved"],
  "summary":"The folder had no note, and now it has one","title":"A note is added"},
  "parts":[{"body":"People asked for it","files":[{"path":"new.txt"},{"lines":{"end":2,"start":1},"path":"a.txt"}],"title":"The note"}],
  "smaller":{"groups":[{"files":[{"path":"moved.txt"}],"label":"Moved"}],"rest":{"label":"Other files"},
  "summary":"The rest"}},
  "root":"/tmp/repo","version":"6770aac81869e6c3c9932a51dfb392a3042cc803fcbaa2b91027bf5ded99a69f"}
  """#
  static let noGuide = #"{"root":"/tmp/repo"}"#
}
