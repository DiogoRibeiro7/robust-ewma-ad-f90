# Basic warnings for GNU/Intel/Flang where available
if (CMAKE_Fortran_COMPILER_ID MATCHES "GNU")
add_compile_options(-Wall -Wextra -Wimplicit-interface -fimplicit-none)
elseif (CMAKE_Fortran_COMPILER_ID MATCHES "Intel")
add_compile_options(-warn all)
endif()
