package main

import (
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"

	"github.com/andybalholm/brotli"
)

type encodingKind uint8

const (
	encIdentity encodingKind = iota
	encGzip
	encBrotli
)

func (e encodingKind) contentEncoding() string {
	switch e {
	case encBrotli:
		return "br"
	case encGzip:
		return "gzip"
	default:
		return ""
	}
}

func encodingETag(sum [sha256.Size]byte, enc encodingKind) string {
	base := hex.EncodeToString(sum[:8])
	switch enc {
	case encBrotli:
		return `"` + base + `-br"`
	case encGzip:
		return `"` + base + `-gz"`
	default:
		return `"` + base + `"`
	}
}

func brotliBytes(src []byte, level int) ([]byte, error) {
	var buf bytes.Buffer
	bw := brotli.NewWriterLevel(&buf, level)
	if _, err := bw.Write(src); err != nil {
		_ = bw.Close()
		return nil, err
	}
	if err := bw.Close(); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

func gzipBytes(src []byte) ([]byte, error) {
	var buf bytes.Buffer
	zw, err := gzip.NewWriterLevel(&buf, gzip.BestCompression)
	if err != nil {
		return nil, err
	}
	if _, err := zw.Write(src); err != nil {
		_ = zw.Close()
		return nil, err
	}
	if err := zw.Close(); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// negotiateEncoding implements RFC 9110 Accept-Encoding q-value negotiation,
// preferring Brotli > Gzip > Identity when quality weights tie.
func negotiateEncoding(acceptEncoding string, hasBr, hasGz bool) encodingKind {
	if (!hasBr && !hasGz) || strings.TrimSpace(acceptEncoding) == "" {
		return encIdentity
	}

	var (
		seenBr, seenGz, seenWild bool
		qBr, qGz, qWild          float64
	)

	for item := range strings.SplitSeq(acceptEncoding, ",") {
		part := strings.TrimSpace(item)
		if part == "" {
			continue
		}

		coding := part
		q := 1.0
		if semi := strings.IndexByte(part, ';'); semi >= 0 {
			coding = strings.TrimSpace(part[:semi])
			params := part[semi+1:]
			for param := range strings.SplitSeq(params, ";") {
				kv := strings.TrimSpace(param)
				if len(kv) >= 2 && (kv[0] == 'q' || kv[0] == 'Q') && kv[1] == '=' {
					if parsed, err := strconv.ParseFloat(strings.TrimSpace(kv[2:]), 64); err == nil {
						if parsed < 0 {
							parsed = 0
						} else if parsed > 1 {
							parsed = 1
						}
						q = parsed
					}
				}
			}
		}

		switch strings.ToLower(coding) {
		case "br":
			if !seenBr || q > qBr {
				qBr = q
			}
			seenBr = true
		case "gzip", "x-gzip":
			if !seenGz || q > qGz {
				qGz = q
			}
			seenGz = true
		case "*":
			if !seenWild || q > qWild {
				qWild = q
			}
			seenWild = true
		}
	}

	effBr := 0.0
	if hasBr {
		if seenBr {
			effBr = qBr
		} else if seenWild {
			effBr = qWild
		}
	}

	effGz := 0.0
	if hasGz {
		if seenGz {
			effGz = qGz
		} else if seenWild {
			effGz = qWild
		}
	}

	if effBr <= 0 && effGz <= 0 {
		return encIdentity
	}
	if effBr >= effGz {
		return encBrotli
	}
	return encGzip
}
