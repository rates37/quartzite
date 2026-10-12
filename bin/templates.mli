(** The files [quartzite init] writes, read from the repository's templates/ directory at
    build time. Each holds placeholders of the form [{{name}}], filled in by [Skeleton]. *)

val dune_project : string
val dune : string
val quartus_dune : string
val design_ml : string
val main_ml : string
val test_dune : string
val test_design_ml : string
val gitignore : string
val readme : string
