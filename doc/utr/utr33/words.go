package main

// #cgo LDFLAGS: -L. -lwords -Wl,-rpath,.
// #include <stdlib.h>
// #include "words.h"
import "C"

import (
	"fmt"
	"unsafe"
)

func main() {
	s := C.CString("Go calls a Unicon procedure through cgo")
	defer C.free(unsafe.Pointer(s))
	fmt.Println(C.count(s), "words, longest", C.GoString(C.longest(s)))
}
