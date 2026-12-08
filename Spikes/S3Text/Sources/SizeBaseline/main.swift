import NodalCRDT
var t = TextCRDT()
_ = t.insert(CommandLine.arguments.last ?? "", at: 0, replica: .init(), nextSeq: 0)
print(t.string)
