import Automerge
import NodalCRDT
var t = TextCRDT()
_ = t.insert(CommandLine.arguments.last ?? "", at: 0, replica: .init(), nextSeq: 0)
let doc = Document()
let text = try doc.putObject(obj: .ROOT, key: "note", ty: .Text)
try doc.spliceText(obj: text, start: 0, delete: 0, value: t.string)
let copy = try Document(doc.save())
print(try copy.text(obj: text))
