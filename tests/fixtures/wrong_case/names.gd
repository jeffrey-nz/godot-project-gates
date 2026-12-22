extends RefCounted
## A planted fault: the folder is tests/, and this asks for Tests/. A disk that ignores case
## finds the file all the same; the asset check must not.

const NOTE := "res://Tests/fixtures/Mixed_Case.txt"
