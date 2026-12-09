# Makefile for the code release (copied to the release as Makefile by scripts/make_release.sh; 2026-12-07).
# Builds the programs the paper's proofs use into bin/. Needs gcc and nauty 2.9.x (https://pallini.di.uniroma1.it).
#
#   make NAUTY=/path/to/nauty2_9_3            # one nauty build for everything (built with ./configure; make)
#   make NAUTY_AVX2=... NAUTY_SSE42=...       # optional: nauty builds configured for those instruction sets, so the
#                                             # _avx2 / _sse42 binaries never use instructions the CPU lacks
#   make NAUTY_TLS=...                        # optional: a nauty build configured --enable-tls (check_clean uses OpenMP)
#   make geng646 geng656                      # geng with the eq6_4_6 / ge6_5_6 pruning hooks (needs the nauty source
#                                             # tree with geng.c and its W1 objects, i.e. NAUTY after "make")
#   make extend_graphs                        # the one-vertex extender that made the original catalogues
NAUTY       ?= $(HOME)/nauty2_9_3
NAUTY_AVX2  ?= $(NAUTY)
NAUTY_SSE42 ?= $(NAUTY)
NAUTY_TLS   ?= $(NAUTY)

CC        ?= gcc
PORTABLE   = -O3 -march=x86-64-v2 -Wall
AVX2       = -O3 -mpopcnt -mavx2 -DUSE_AVX2
SSE42      = -O3 -mpopcnt -msse4.2 -mno-avx -mno-bmi -mno-bmi2 -DUSE_SSE42
B          = bin
S          = src

PROGS = $(B)/glue_mac $(B)/glue $(B)/pool_filter $(B)/pool_filter_avx2 $(B)/pool_filter_bigrows \
        $(B)/rangeki_avx2 $(B)/rangeki_sse42 $(B)/rangekid11_avx2 $(B)/rangekid11_sse42 $(B)/rangekid10_avx2 \
        $(B)/rangeki_hybrid_avx2 $(B)/rangeki_hybrid_sse42 $(B)/glue_sse42 \
        $(B)/check_clean $(B)/check_clean_sse42 $(B)/refclean $(B)/window_ref $(B)/vbvdel $(B)/canon_parent_filter \
        $(B)/triple_kappa $(B)/kappa34 $(B)/kappa34m $(B)/pendant $(B)/rootfilter $(B)/g6_degree_filter \
        $(B)/edge_glue $(B)/depth0_pairs $(B)/extend_range_k_i_omp $(B)/deletion_screen

.PHONY: all geng646 geng656 extend_graphs clean
all: $(PROGS)

$(B):
	mkdir -p $(B)

# no nauty
$(B)/glue_mac: $(S)/glue_mac.c $(S)/kappa_core.h $(S)/rows_core.h | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/pool_filter: $(S)/pool_filter.c $(S)/kappa_core.h $(S)/window_core.h $(S)/rows_core.h | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/pool_filter_avx2: $(S)/pool_filter.c $(S)/kappa_core.h $(S)/window_core.h $(S)/rows_core.h | $(B)
	$(CC) -O3 -march=x86-64-v3 -Wall -o $@ $<
$(B)/pool_filter_bigrows: $(S)/pool_filter.c $(S)/kappa_core.h $(S)/window_core.h $(S)/rows_core.h | $(B)
	$(CC) $(PORTABLE) -DMAXW_TRI=2048 -o $@ $<
$(B)/refclean: $(S)/refclean.c | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/window_ref: $(S)/window_ref.c | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/vbvdel: $(S)/vbvdel.c | $(B)
	$(CC) -O2 -o $@ $<
$(B)/triple_kappa $(B)/kappa34 $(B)/kappa34m: $(S)/triple_kappa.c $(S)/kappa_core.h | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/pendant: $(S)/pendant.c | $(B)
	$(CC) -O3 -Wall -o $@ $<
$(B)/g6_degree_filter: $(S)/g6_degree_filter.c | $(B)
	$(CC) $(PORTABLE) -o $@ $<
$(B)/edge_glue: $(S)/edge_glue.c | $(B)
	$(CC) $(PORTABLE) -Wno-misleading-indentation -o $@ $<
$(B)/depth0_pairs: $(S)/depth0_pairs.c | $(B)
	$(CC) -O3 -Wall -o $@ $<
# one process; scripts/deletion_screen_parallel.sh runs several sharing one mmapped table
$(B)/deletion_screen: $(S)/deletion_screen.c | $(B)
	$(CC) -O3 -mpopcnt -Wall -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm

# nauty
$(B)/glue: $(S)/glue.c $(S)/glue_patterns.h | $(B)
	$(CC) -O3 -mpopcnt -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm
$(B)/rangeki_avx2: $(S)/extend_range_k_i.c $(S)/kappa_core.h $(S)/window_core.h $(S)/stats_common.h | $(B)
	$(CC) $(AVX2) -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm
$(B)/rangeki_sse42: $(S)/extend_range_k_i.c $(S)/kappa_core.h $(S)/window_core.h $(S)/stats_common.h | $(B)
	$(CC) $(SSE42) -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
# rangekidN: the window-test builds the runs used (triple-level table bound 19, grouped); the release has one source, so
# rangekid10 (kept for tests/test_rangeki_max_deg.sh and the regression check of tests/test_extend_window_lo.sh) is the
# same program as rangekid11
$(B)/rangekid11_avx2 $(B)/rangekid10_avx2: $(S)/extend_range_k_i.c $(S)/kappa_core.h $(S)/window_core.h $(S)/stats_common.h | $(B)
	$(CC) $(AVX2) -DTRI_HB=19 -DTRI_GROUP -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm
$(B)/rangekid11_sse42: $(S)/extend_range_k_i.c $(S)/kappa_core.h $(S)/window_core.h $(S)/stats_common.h | $(B)
	$(CC) $(SSE42) -DTRI_HB=19 -DTRI_GROUP -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
$(B)/glue_sse42: $(S)/glue.c $(S)/glue_patterns.h | $(B)
	$(CC) $(SSE42) -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
$(B)/rangeki_hybrid_avx2: $(S)/rangeki_hybrid.c $(S)/kappa_core.h | $(B)
	$(CC) $(AVX2) -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm
$(B)/rangeki_hybrid_sse42: $(S)/rangeki_hybrid.c $(S)/kappa_core.h | $(B)
	$(CC) $(SSE42) -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
$(B)/extend_range_k_i_omp: $(S)/extend_range_k_i.c $(S)/kappa_core.h $(S)/window_core.h | $(B)
	$(CC) -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$(NAUTY_TLS) -o $@ $< $(NAUTY_TLS)/nauty.a -lm
$(B)/check_clean: $(S)/check_clean.c | $(B)
	$(CC) -O3 -mpopcnt -fopenmp -I$(NAUTY_TLS) -o $@ $< $(NAUTY_TLS)/nauty.a -lm
$(B)/check_clean_sse42: $(S)/check_clean.c | $(B)
	$(CC) $(SSE42) -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
$(B)/canon_parent_filter: $(S)/canon_parent_filter.c | $(B)
	$(CC) $(PORTABLE) -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm
$(B)/rootfilter: $(S)/rootfilter.c | $(B)
	$(CC) -O3 -march=native -I$(NAUTY) -o $@ $< $(NAUTY)/nauty.a -lm

# geng with a pruning hook (nauty's documented PRUNE mechanism; as in tests/test_rootfilter_prune_hooks.sh)
GENGW = $(CC) -O3 -march=native -DMAXN=WORDSIZE -DWORDSIZE=32 -I$(NAUTY)
GENGO = $(NAUTY)/gtoolsW.o $(NAUTY)/nautyW1.o $(NAUTY)/nautilW1.o $(NAUTY)/naugraphW1.o $(NAUTY)/schreierW.o $(NAUTY)/naurng.o
geng646: $(B)/geng646
geng656: $(B)/geng656
$(B)/geng646: $(S)/prune646.c | $(B)
	$(GENGW) -DPRUNE=prune646 -o $@ $(NAUTY)/geng.c $< $(GENGO)
$(B)/geng656: $(S)/prune656.c | $(B)
	$(GENGW) -DPRUNE=prune656 -o $@ $(NAUTY)/geng.c $< $(GENGO)

extend_graphs: $(B)/extend_graphs $(B)/extend_graphs_avx2 $(B)/extend_graphs_sse42
$(B)/extend_graphs: $(S)/extend_graphs.c include/common_regular.h | $(B)
	$(CC) -O3 -mpopcnt -Iinclude -I$(NAUTY) -o $@ $< $(NAUTY)/nauty.a -lm
$(B)/extend_graphs_avx2: $(S)/extend_graphs.c include/common_regular.h | $(B)
	$(CC) $(AVX2) -Iinclude -I$(NAUTY_AVX2) -o $@ $< $(NAUTY_AVX2)/nauty.a -lm
$(B)/extend_graphs_sse42: $(S)/extend_graphs.c include/common_regular.h | $(B)
	$(CC) $(SSE42) -Iinclude -I$(NAUTY_SSE42) -o $@ $< $(NAUTY_SSE42)/nauty.a -lm

clean:
	rm -f $(PROGS) $(B)/geng646 $(B)/geng656 $(B)/extend_graphs $(B)/extend_graphs_avx2 $(B)/extend_graphs_sse42
