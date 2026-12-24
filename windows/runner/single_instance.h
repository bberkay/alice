#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <optional>
#include <string>

// There is one Alice at a time, as on Linux: two would write the same library.
// Starting it again brings the window that is there to the front, and a book
// opened with Alice from Explorer goes to the Alice that is running.

// Whether this process is the one Alice. If another is running already, the
// books this one was started with are handed to it and false is returned.
bool BecomeTheOnlyOne();

// The path of the book in a WM_COPYDATA message that another Alice has sent,
// empty if that was started without one. Nothing if the message is not from an
// Alice.
std::optional<std::wstring> BookIn(const COPYDATASTRUCT* data);

#endif  // RUNNER_SINGLE_INSTANCE_H_
