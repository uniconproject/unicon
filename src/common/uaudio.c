/*
 * uaudio.c - the player behind PlayAudio(), in every build with audio.
 *
 * Sounds are read here and mixed here, so a program hears the same from
 * SDL3 as from OpenAL, each of which only takes the sum of them to the
 * audio device.  A WAV file is read into memory; an Opus or Ogg Vorbis
 * file is decoded as it plays.  MIDI files go to the system's own sequencer where
 * it has one: macOS, and Windows.
 *
 * Plain C, compiled outside rtt.
 */

#include "../h/define.h"
#include "../h/config.h"

#ifdef UAudio

#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#ifdef SDLAudio
#include <SDL3/SDL.h>
#else                                   /* SDLAudio */
#include <pthread.h>
#endif                                  /* SDLAudio */

#ifdef OpenALAudio
#include <pthread.h>
#include <unistd.h>
#include <AL/al.h>
#include <AL/alc.h>
#endif                                  /* OpenALAudio */

#if defined(HAVE_LIBOGG) && defined(HAVE_LIBVORBIS) && \
    defined(HAVE_LIBVORBISFILE)
#define OggAudio
#include <vorbis/vorbisfile.h>
#endif

#ifdef OpusAudio
#include <opus/opus_multistream.h>
#endif

/* the sequencer's libraries come with SDL's */
#if defined(SDLAudio) && (defined(__APPLE__) || defined(_WIN32))
#define Sequencer
#ifdef __APPLE__
#include <AudioToolbox/MusicPlayer.h>
#include <CoreFoundation/CoreFoundation.h>
#endif
#ifdef _WIN32
#include <windows.h>                    /* mmsystem.h needs its types */
#include <mmsystem.h>
#endif
#endif                                  /* SDLAudio && ... */

#include "../h/uaudio.h"

#define VOICES          32              /* sounds that play together */
#define RATE            48000           /* frames a second that are mixed */
#define BLOCK           512             /* frames mixed at a time */
#define OGGBUF          4096            /* bytes decoded at a time */

/*
 * A sound that plays.  The mutex covers all of them.  It is held while a
 * block is mixed, and never across a call of the audio library, which may
 * hold a lock of its own while it asks for a block.
 */
struct voice {
   int handle;                          /* 0 if nobody holds it any more */
   int used;
   int ending;                          /* fade out over one block, then stop */
   struct uaudio_sound a;
   double now[2];                       /* how loud the last frame was */
   /* its samples, from memory or a compressed file */
   float *pcm;
   long frames, next;                   /* how many, and the next to take */
   int channels;                        /* 1 or 2 */
   double rate;
#ifdef OggAudio
   OggVorbis_File *ogg;
   char obuf[OGGBUF];
   int ogot, oat;                       /* bytes in obuf, and taken from it */
   int ochannels;
#endif
#ifdef OpusAudio
   struct opus *opus;
#endif
   /* four frames around the point that is heard, between h[1] and h[2] */
   float h[4][2];
   double frac;
   int after;                           /* frames in h after the last one */
};

static struct voice voice[VOICES];
static int serial;                      /* tells old handles from new ones */

/* the handle of the sound in slot i, VOICES for MIDI; the mutex is held */
#define SLOTS           (VOICES + 1)
static int new_handle(int i)
{
   if (++serial > 0x7fffffff / SLOTS - 1)
      serial = 1;
   return serial * SLOTS + i;
}

#ifdef SDLAudio
static SDL_Mutex *mutex;
static SDL_SpinLock mutex_init;

static void LOCK(void)
{
   if (mutex == NULL) {
      SDL_LockSpinlock(&mutex_init);
      if (mutex == NULL)
         mutex = SDL_CreateMutex();
      SDL_UnlockSpinlock(&mutex_init);
      }
   SDL_LockMutex(mutex);
}

static void UNLOCK(void)
{
   SDL_UnlockMutex(mutex);
}
#else                                   /* SDLAudio */
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;

static void LOCK(void)
{
   pthread_mutex_lock(&mutex);
}

static void UNLOCK(void)
{
   pthread_mutex_unlock(&mutex);
}
#endif                                  /* SDLAudio */

/*
 * Reading sounds
 */

static unsigned long le(const unsigned char *p, int n)
{
   unsigned long v = 0;
   while (n-- > 0)
      v = v << 8 | p[n];
   return v;
}

/* the kinds of WAV file */
#define W_PCM   1
#define W_MS    2                       /* Microsoft's ADPCM */
#define W_FLOAT 3
#define W_ALAW  6
#define W_MULAW 7
#define W_IMA   0x11                    /* IMA's ADPCM */

/* one sample of a WAV file, from -1 to 1 */
static float sample(const unsigned char *p, int bytes, int kind)
{
   int b, e, m;

   switch (kind) {
      case W_FLOAT:
         if (bytes == 4) {
            unsigned int u = (unsigned int)le(p, 4);
            float f;
            memcpy(&f, &u, 4);
            return f;
            }
         else {
            unsigned long long u = (unsigned long long)le(p + 4, 4) << 32 |
                                   le(p, 4);
            double d;
            memcpy(&d, &u, 8);
            return (float)d;
            }
      case W_MULAW:                     /* the bits are upside down */
         b = ~p[0];
         m = ((((b & 15) << 3) + 132) << (b >> 4 & 7)) - 132;
         return (b & 128 ? -m : m) / 32768.0f;
      case W_ALAW:                      /* every other bit is */
         b = p[0] ^ 0x55;
         e = b >> 4 & 7;
         m = ((b & 15) << 4) + (e > 0 ? 264 : 8);
         if (e > 1)
            m <<= e - 1;
         return (b & 128 ? m : -m) / 32768.0f;
      }
   switch (bytes) {
      case 1: return (p[0] - 128) / 128.0f;
      case 2: return (short)le(p, 2) / 32768.0f;
      case 3: return (int)(le(p, 3) << 8 & 0xffffffffUL) / 2147483648.0f;
      default: return (int)(le(p, 4) & 0xffffffffUL) / 2147483648.0f;
      }
}

static int clip16(int v)
{
   return v > 32767 ? 32767 : v < -32768 ? -32768 : v;
}

/* sample i of one channel, among those of all the channels */
static void put16(unsigned char *out, long i, int v)
{
   out[2 * i] = v & 255;
   out[2 * i + 1] = v >> 8 & 255;
}

/*
 * Expand a block of IMA's ADPCM to 16 bits a sample, n for each channel.
 * It starts with a sample and a step for each channel; then come 8
 * samples of one channel, 8 of the next, and so on, 4 bits each.
 */
static void ima_block(const unsigned char *s, int channels, long n,
                      unsigned char *out)
{
   static const short steps[89] = {
      7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37,
      41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173,
      190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
      724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
      2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894,
      6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289,
      16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
      };
   static const signed char turn[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };
   int c, v, at, b, d, step;
   long i;

   for (c = 0; c < channels; c++) {
      v = (short)le(s + 4 * c, 2);
      at = s[4 * c + 2] > 88 ? 88 : s[4 * c + 2];
      put16(out, c, v);
      for (i = 0; i + 1 < n; i++) {
         b = s[4 * (channels + i / 8 * channels + c) + i % 8 / 2];
         b = i & 1 ? b >> 4 : b & 15;
         step = steps[at];
         d = step >> 3;
         if (b & 1) d += step >> 2;
         if (b & 2) d += step >> 1;
         if (b & 4) d += step;
         v = clip16(b & 8 ? v - d : v + d);
         at += turn[b & 7];
         at = at < 0 ? 0 : at > 88 ? 88 : at;
         put16(out, (i + 1) * channels + c, v);
         }
      }
}

/*
 * The same for Microsoft's ADPCM.  Its block starts with the number of a
 * pair of the coefs, a step and two samples, the later one first, for all
 * the channels; then the channels take turns.  Returns 0 if it is wrong.
 */
static int ms_block(const unsigned char *s, int channels, long n,
                    const unsigned char *coefs, int ncoefs,
                    unsigned char *out)
{
   static const short grow[16] = {
      230, 230, 230, 230, 307, 409, 512, 614,
      768, 614, 512, 409, 307, 230, 230, 230
      };
   int c, v, v1, v2, k1, k2, b;
   long i, at;
   long long step;

   for (c = 0; c < channels; c++) {
      if (s[c] >= ncoefs)
         return 0;
      k1 = (short)le(coefs + 4 * s[c], 2);
      k2 = (short)le(coefs + 4 * s[c] + 2, 2);
      step = (short)le(s + channels + 2 * c, 2);
      v1 = (short)le(s + 3 * channels + 2 * c, 2);
      v2 = (short)le(s + 5 * channels + 2 * c, 2);
      put16(out, c, v2);
      if (n > 1)
         put16(out, channels + c, v1);
      for (i = 2; i < n; i++) {
         at = (i - 2) * channels + c;
         b = s[7 * channels + at / 2];
         b = at & 1 ? b & 15 : b >> 4;
         v = clip16((int)(((long long)v1 * k1 + (long long)v2 * k2) / 256 +
                          (b & 8 ? b - 16 : b) * step));
         put16(out, i * channels + c, v);
         v2 = v1;
         v1 = v;
         step = step * grow[b] / 256;
         if (step < 16) step = 16;
         if (step > 0x7fffff) step = 0x7fffff;
         }
      }
   return 1;
}

/*
 * Expand ADPCM to 16 bits a sample.  Returns what malloc() gave, and in
 * *frames how many samples each channel has.
 */
static unsigned char *expand(const unsigned char *fmt, long fmtlen, int kind,
                             const unsigned char *data, long size,
                             long *frames)
{
   int channels = (int)le(fmt + 2, 2), align = (int)le(fmt + 12, 2);
   int head = (kind == W_IMA ? 4 : 7) * channels, ncoefs = 0;
   long n, blocks, i, len, got = 0;
   unsigned char *out;

   if (le(fmt + 14, 2) != 4 || channels > 16 || align <= head)
      return NULL;
   if (kind == W_MS && (fmtlen < 22 || (ncoefs = (int)le(fmt + 20, 2)) < 1 ||
                        fmtlen < 22 + 4L * ncoefs))
      return NULL;
#define SAMPLES(len) (kind == W_IMA ? \
   ((len) - head) / (4 * channels) * 8 + 1 : \
   ((len) - head) * 2 / channels + 2)
   n = SAMPLES(align);
   blocks = size / align + 1;
   if (blocks > 0x7fffffffL / (2 * channels) / n ||
       (out = malloc(blocks * n * channels * 2)) == NULL)
      return NULL;
   for (i = 0; i < size; i += align) {
      len = size - i < align ? size - i : align;
      if (len < head)
         break;
      n = SAMPLES(len);
      if (kind == W_IMA)
         ima_block(data + i, channels, n, out + got * channels * 2);
      else if (!ms_block(data + i, channels, n, fmt + 22, ncoefs,
                         out + got * channels * 2))
         break;
      got += n;
      }
#undef SAMPLES
   *frames = got;
   return out;
}

/*
 * Take the samples out of the image of a WAV file.  Returns 0 if it is not
 * one, or is of an unknown kind.
 */
static int read_wav(struct voice *v, const unsigned char *s, long len)
{
   const unsigned char *fmt = NULL, *data = NULL;
   unsigned char *more = NULL;
   long at, n, size = 0, fmtlen = 0, i, fact = 0;
   int kind, channels, bytes, c;

   if (len < 12 || memcmp(s, "RIFF", 4) || memcmp(s + 8, "WAVE", 4))
      return 0;
   for (at = 12; at + 8 <= len && data == NULL; at += 8 + n + (n & 1)) {
      n = (long)(le(s + at + 4, 4) & 0x7fffffffUL);
      if (n > len - at - 8)
         n = len - at - 8;              /* the file was cut short */
      if (!memcmp(s + at, "fmt ", 4) && n >= 16) {
         fmt = s + at + 8;
         fmtlen = n;
         }
      else if (!memcmp(s + at, "fact", 4) && n >= 4)
         fact = (long)(le(s + at + 8, 4) & 0x7fffffffUL);
      else if (!memcmp(s + at, "data", 4)) {
         data = s + at + 8;
         size = n;
         }
      }
   if (fmt == NULL || data == NULL)
      return 0;
   kind = (int)le(fmt, 2);
   if (kind == 0xfffe && fmtlen >= 26)
      kind = (int)le(fmt + 24, 2);      /* its kind is further on */
   channels = (int)le(fmt + 2, 2);
   bytes = (int)(le(fmt + 14, 2) + 7) / 8;
   if (channels < 1 || le(fmt + 4, 4) == 0 || le(fmt + 4, 4) > 1000000)
      return 0;                         /* as rate= for a list */
   v->rate = (double)le(fmt + 4, 4);
   v->channels = channels == 2 ? 2 : 1;
   switch (kind) {
      case W_PCM:
         if (bytes < 1 || bytes > 4)
            return 0;
         break;
      case W_FLOAT:
         if (bytes != 4 && bytes != 8)
            return 0;
         break;
      case W_ALAW: case W_MULAW:
         if (bytes != 1)
            return 0;
         break;
      case W_IMA: case W_MS:
         data = more = expand(fmt, fmtlen, kind, data, size, &v->frames);
         if (more == NULL)
            return 0;
         if (fact > 0 && fact < v->frames)
            v->frames = fact;           /* the last block is not full */
         kind = W_PCM;
         bytes = 2;
         break;
      default:
         return 0;
      }
   if (more == NULL)
      v->frames = size / ((long)bytes * channels);
   if (v->frames < 1 ||
       (size_t)v->frames > SIZE_MAX / sizeof(float) / v->channels ||
       (v->pcm = malloc(v->frames * v->channels * sizeof(float))) == NULL) {
      free(more);
      return 0;
      }
   if (kind == W_PCM && bytes == 2 && channels <= 2) {
      /* what most files have, so without a call for each sample */
      n = v->frames * channels;
      for (i = 0; i < n; i++)
         v->pcm[i] = (short)(data[2 * i] | data[2 * i + 1] << 8) / 32768.0f;
      free(more);
      return 1;
      }
   for (i = 0; i < v->frames; i++)
      for (c = 0; c < v->channels; c++)
         v->pcm[i * v->channels + c] =
            sample(data + (i * channels + c) * bytes, bytes, kind);
   if (channels > 2)                    /* the mean of them all */
      for (i = 0; i < v->frames; i++) {
         for (c = 1; c < channels; c++)
            v->pcm[i] += sample(data + (i * channels + c) * bytes, bytes,
                                kind);
         v->pcm[i] /= channels;
         }
   free(more);
   return 1;
}

#ifdef OpusAudio
/*
 * Opus files
 *
 * The library decodes packets.  They are in the pages of an Ogg stream,
 * which RFC 3533 describes, and RFC 7845 how Opus is put in them: a packet
 * that says how to decode the others, one with the title and the like, and
 * then the sound.  One stream can follow another in a file.
 */
#define OPUSRATE        48000           /* it can always decode to this rate */
#define OPUSFRAMES      5760            /* in the longest packet, 120 ms */
#define OPUSPACKET      65536           /* bytes; no longer one has sound */
#define OPUSIDLE        1000            /* pages and packets without sound */

#define P_CONTINUED     1               /* flags of a page */
#define P_FIRST         2
#define P_LAST          4

struct opus {
   FILE *f;
   OpusMSDecoder *decoder;              /* of the stream that plays */
   int channels;                        /* 0 before the first stream */
   enum { S_NONE, S_TITLE, S_SOUND } next;      /* what the packet is */
   unsigned long serial;                /* the number of the stream */
   /* the page: packets have pieces of 255 bytes and a shorter last one */
   int flags;
   unsigned char piece[255];
   int pieces, at;
   long long frames;                    /* that the stream has up to its end */
   long long left;                      /* and that this page still gives */
   int skip;                            /* frames before the sound starts */
   unsigned char packet[OPUSPACKET];
   long len;
   float *pcm;                          /* what is decoded */
   int got, taken;                      /* how many frames, and how far */
   int idle;                            /* pages and packets without sound */
};

/* go to the next page of the stream, or of a new one; 0 if there is none */
static int opus_page(struct opus *o)
{
   unsigned char h[27];
   unsigned long serial;
   long long frames;
   long size;
   int i;

   for (;;) {
      if (o->flags & P_LAST)
         o->next = S_NONE;
      if (++o->idle > OPUSIDLE)
         return 0;
      if (fread(h, 1, 27, o->f) != 27 || memcmp(h, "OggS\0", 5) ||
          fread(o->piece, 1, h[26], o->f) != h[26])
         return 0;
      serial = le(h + 14, 4);
      if ((h[5] & P_FIRST) && o->next != S_TITLE) {
         o->next = S_NONE;
         o->serial = serial;
         o->frames = 0;
         break;
         }
      if (o->next != S_NONE && serial == o->serial)
         break;
      if (o->channels == 0)
         return 0;                      /* the file begins with others */
      for (size = i = 0; i < h[26]; i++)
         size += o->piece[i];
      if (fseek(o->f, size, SEEK_CUR) != 0)
         return 0;
      }
   o->flags = h[5];
   o->pieces = h[26];
   o->at = 0;
   if (!(o->flags & P_CONTINUED))
      o->len = 0;
   else if (o->len == 0)                /* where it began is lost */
      while (o->at < o->pieces) {
         i = o->piece[o->at++];
         if (fseek(o->f, i, SEEK_CUR) != 0)
            return 0;
         if (i < 255)
            break;
         }
   /*
    * A page says how many frames the stream has up to its last packet.
    * The last page can have fewer than its packets.
    */
   o->left = -1;
   frames = (long long)((unsigned long long)le(h + 10, 4) << 32 |
                        le(h + 6, 4));
   if (frames >= 0) {                   /* -1: no packet ends on the page */
      if (o->flags & P_LAST)
         o->left = frames > o->frames ? frames - o->frames : 0;
      o->frames = frames;
      }
   return 1;
}

/* read the next packet; 0 if there is none */
static int opus_packet(struct opus *o)
{
   unsigned char rest[255];
   int n;

   for (;;) {
      while (o->at < o->pieces) {
         n = o->piece[o->at++];
         if (o->len + n <= OPUSPACKET) {
            if (fread(o->packet + o->len, 1, n, o->f) != (size_t)n)
               return 0;
            }
         else if (fread(rest, 1, n, o->f) != (size_t)n)
            return 0;
         if (o->len <= OPUSPACKET)
            o->len += n;
         if (n < 255)
            return 1;
         }
      if (!opus_page(o))
         return 0;
      }
}

/* prepare for the stream whose first packet is there; 0 if it is not Opus */
static int opus_stream(struct opus *o)
{
   static const unsigned char two[2] = { 0, 1 };
   const unsigned char *p = o->packet, *map = two;
   int channels, streams = 1, coupled, err;
   float *pcm;

   if (o->len < 19 || o->len > OPUSPACKET || memcmp(p, "OpusHead", 8) ||
       p[8] > 15 || (channels = p[9]) < 1)
      return 0;
   coupled = channels - 1;
   if (p[18] == 1 && channels <= 8 && o->len >= 21 + channels) {
      streams = p[19];                  /* the channels of loudspeakers */
      coupled = p[20];
      map = p + 21;
      }
   else if (p[18] != 0 || channels > 2)
      return 0;
   if (o->decoder != NULL)
      opus_multistream_decoder_destroy(o->decoder);
   o->decoder = opus_multistream_decoder_create(OPUSRATE, channels, streams,
                                                coupled, map, &err);
   if (o->decoder == NULL)
      return 0;
   opus_multistream_decoder_ctl(o->decoder,
                                OPUS_SET_GAIN((short)le(p + 16, 2)));
   pcm = realloc(o->pcm, sizeof(float) * OPUSFRAMES * channels);
   if (pcm == NULL)
      return 0;
   o->pcm = pcm;
   o->channels = channels;
   o->skip = (int)le(p + 10, 2);
   return 1;
}

/* decode the next packet with sound; 0 at the end */
static int opus_more(struct opus *o)
{
   int n;

   o->got = o->taken = o->idle = 0;
   while (o->got <= o->taken) {
      o->len = 0;                       /* opus_packet() adds to it */
      if (++o->idle > OPUSIDLE || !opus_packet(o))
         return 0;
      if (o->next == S_NONE) {
         if (opus_stream(o))
            o->next = S_TITLE;
         }
      else if (o->next == S_TITLE)
         o->next = S_SOUND;
      else if (o->len > 0 && o->len <= OPUSPACKET) {
         n = opus_multistream_decode_float(o->decoder, o->packet,
                                           (opus_int32)o->len, o->pcm,
                                           OPUSFRAMES, 0);
         if (n <= 0)
            continue;                   /* a damaged one */
         if (o->left >= 0) {
            if (n > o->left)
               n = (int)o->left;
            o->left -= n;
            }
         o->got = n;
         o->taken = o->skip < n ? o->skip : n;
         o->skip -= o->taken;
         }
      }
   return 1;
}

static void opus_free(struct opus *o)
{
   if (o->decoder != NULL)
      opus_multistream_decoder_destroy(o->decoder);
   free(o->pcm);
   free(o);
}

/* start again at the first stream */
static int opus_rewind(struct opus *o)
{
   o->next = S_NONE;
   o->flags = o->pieces = o->at = 0;
   return fseek(o->f, 0L, SEEK_SET) == 0;
}

/* a player of f, which is then its to close, or NULL if there is no Opus */
static struct opus *opus_open(FILE *f)
{
   struct opus *o = calloc(1, sizeof *o);

   if (o == NULL)
      return NULL;
   o->f = f;
   if (opus_rewind(o) && opus_more(o))
      return o;
   opus_free(o);
   return NULL;
}
#endif                                  /* OpusAudio */

#if !defined(OpusAudio) || !defined(OggAudio)
/* whether the first packet of an Ogg file, which is behind the table of
   its pieces, begins with the n characters of name */
static int ogg_kind(const unsigned char *head, size_t len, const char *name,
                    size_t n)
{
   return len > 27 && len >= 27 + head[26] + n &&
          !memcmp(head + 27 + head[26], name, n);
}
#endif                                  /* !OpusAudio || !OggAudio */

/*
 * Open the sound of a file for v, which is all zeros.  Returns 0 if that
 * cannot be done, with the reason in *why.
 */
static int read_sound(struct voice *v, const char *path, const char **why)
{
   FILE *f;
   unsigned char head[64], *s;
   size_t got;
   long len;
   int ok = 0;

   if ((f = fopen(path, "rb")) == NULL) {
      *why = strerror(errno);
      return 0;
      }
   *why = "not a sound that Unicon plays";
   got = fread(head, 1, sizeof head, f);
   if (got > 4 && !memcmp(head, "OggS", 4)) {
#ifdef OpusAudio
      if ((v->opus = opus_open(f)) != NULL) {
         v->rate = OPUSRATE;
         return 1;
         }
#else                                   /* OpusAudio */
      if (ogg_kind(head, got, "OpusHead", 8))
         *why = "Unicon was built without Opus";
#endif                                  /* OpusAudio */
      fclose(f);
#ifdef OggAudio
      if ((v->ogg = malloc(sizeof(OggVorbis_File))) == NULL)
         return 0;
      if (ov_fopen(path, v->ogg) < 0) {
         free(v->ogg);
         v->ogg = NULL;
         return 0;
         }
      v->rate = ov_info(v->ogg, -1)->rate;
      return 1;
#else                                   /* OggAudio */
      if (ogg_kind(head, got, "\001vorbis", 7))
         *why = "Unicon was built without Ogg Vorbis";
      return 0;
#endif                                  /* OggAudio */
      }
   if (got > 4 && !memcmp(head, "RIFF", 4) && fseek(f, 0L, SEEK_END) == 0 &&
       (len = ftell(f)) > 0 && (s = malloc(len)) != NULL) {
      rewind(f);
      if (fread(s, 1, len, f) == (size_t)len)
         ok = read_wav(v, s, len);
      free(s);
      }
   fclose(f);
   return ok;
}

/* free what a sound holds */
static void drop(struct voice *v)
{
   free(v->pcm);
#ifdef OggAudio
   if (v->ogg != NULL) {
      ov_clear(v->ogg);
      free(v->ogg);
      }
#endif                                  /* OggAudio */
#ifdef OpusAudio
   if (v->opus != NULL) {
      fclose(v->opus->f);
      opus_free(v->opus);
      }
#endif                                  /* OpusAudio */
   memset(v, 0, sizeof *v);
}

/*
 * Mixing
 */

/* put the next frame of the sound in f; 0 after the last */
static int next_frame(struct voice *v, float *f)
{
#ifdef OggAudio
   if (v->ogg != NULL) {
      int again = 0, section;
      short s[2];

      while (v->oat >= v->ogot) {
         long n = ov_read(v->ogg, v->obuf, OGGBUF,
#ifdef WORDS_BIGENDIAN
                          1,
#else
                          0,
#endif
                          2, 1, &section);
         if (n == OV_HOLE)
            continue;
         if (n <= 0) {
            if (n < 0 || !v->a.loop || again++ || ov_pcm_seek(v->ogg, 0) != 0)
               return 0;
            continue;
            }
         v->ochannels = ov_info(v->ogg, -1)->channels;
         v->ogot = (int)n;
         v->oat = 0;
         }
      memcpy(s, v->obuf + v->oat, 2);
      s[1] = s[0];
      if (v->ochannels > 1)
         memcpy(s + 1, v->obuf + v->oat + 2, 2);
      v->oat += 2 * v->ochannels;
      f[0] = s[0] / 32768.0f;
      f[1] = s[1] / 32768.0f;
      return 1;
      }
#endif                                  /* OggAudio */
#ifdef OpusAudio
   if (v->opus != NULL) {
      struct opus *o = v->opus;
      const float *s;
      int c;

      if (o->taken >= o->got && !opus_more(o) &&
          !(v->a.loop && opus_rewind(o) && opus_more(o)))
         return 0;
      s = o->pcm + (long)o->taken++ * o->channels;
      f[0] = s[0];
      f[1] = s[o->channels - 1];
      if (o->channels > 2) {            /* the mean of them all */
         for (c = 1; c < o->channels; c++)
            f[0] += s[c];
         f[0] = f[1] = f[0] / o->channels;
         }
      return 1;
      }
#endif                                  /* OpusAudio */
   if (v->next >= v->frames) {
      if (!v->a.loop)
         return 0;
      v->next = 0;
      }
   f[0] = v->pcm[v->next * v->channels];
   f[1] = v->pcm[v->next * v->channels + v->channels - 1];
   v->next++;
   return 1;
}

/* move on by one frame of the sound */
static void advance(struct voice *v)
{
   memmove(v->h[0], v->h[1], 3 * sizeof v->h[0]);
   if (v->after || !next_frame(v, v->h[3])) {
      v->h[3][0] = v->h[3][1] = 0.0f;
      v->after++;
      }
}

/*
 * How loud v is in the left and the right ear.  A placed sound is half as
 * loud at its reach, and an ear still hears some of what is on the other
 * side.
 */
static void loudness(struct voice *v, double *ear)
{
   struct uaudio_sound *a = &v->a;
   double d = 0.0, side = 0.0;
   int i;

   ear[0] = ear[1] = a->volume;
   if (!a->placed)
      return;
   for (i = 0; i < 3; i++) {
      double x = a->at[i] - a->eye[i];
      d += x * x;
      side += x * a->right[i];
      }
   ear[0] = ear[1] = a->volume / (1.0 + d / (a->reach * a->reach));
   d = sqrt(d) + 0.05 * a->reach;       /* close by, it is on no side */
   side = (1.0 + 0.8 * side / d) * 0.7853981633974483;
   d = 1.4142135623730951 * cos(side);
   if (d < 1.0) ear[0] *= d;
   d = 1.4142135623730951 * sin(side);
   if (d < 1.0) ear[1] *= d;
}

/* add the next n frames of v to out */
static void mix_voice(struct voice *v, float *out, int n)
{
   double step = v->rate * v->a.pitch / RATE;
   double to[2], by[2];
   int i, c;

   if (v->ending)
      to[0] = to[1] = 0.0;
   else
      loudness(v, to);
   for (c = 0; c < 2; c++)              /* a sudden change would click */
      by[c] = (to[c] - v->now[c]) / n;
   for (i = 0; i < n && v->after < 3; i++) {
      float t = (float)v->frac, f[2];

      for (c = 0; c < 2; c++) {
         float a = v->h[0][c], b = v->h[1][c], d = v->h[2][c], e = v->h[3][c];
         f[c] = b;
         if (t > 0.0f)                  /* a cubic through the four */
            f[c] += 0.5f * t * (d - a + t * (2.0f * a - 5.0f * b + 4.0f * d -
                    e + t * (3.0f * (b - d) + e - a)));
         }
      if (v->a.placed)                  /* from one point */
         f[0] = f[1] = 0.5f * (f[0] + f[1]);
      for (c = 0; c < 2; c++) {
         v->now[c] += by[c];
         out[2 * i + c] += f[c] * (float)v->now[c];
         }
      for (v->frac += step; v->frac >= 1.0 && v->after < 3; v->frac -= 1.0)
         advance(v);
      }
   v->now[0] = to[0];
   v->now[1] = to[1];
   if (v->ending || v->after >= 3)
      drop(v);
}

/* the sum of all sounds, n frames of it */
static void mix(float *out, int n)
{
   int i;

   memset(out, 0, 2 * n * sizeof(float));
   LOCK();
   for (i = 0; i < VOICES; i++)
      if (voice[i].used)
         mix_voice(&voice[i], out, n);
   UNLOCK();
   for (i = 0; i < 2 * n; i++)
      if (out[i] > 1.0f) out[i] = 1.0f;
      else if (out[i] < -1.0f) out[i] = -1.0f;
}

static void nap(int ms)
{
#ifdef SDLAudio
   SDL_Delay(ms);
#else
   usleep(ms * 1000);
#endif
}

/*
 * The audio device.  open_device() returns 0 if there is none; it is then
 * not tried again at every call.
 */
#ifdef SDLAudio
static void SDLCALL feed(void *data, SDL_AudioStream *stream,
                         int additional, int total)
{
   float out[2 * BLOCK];
   int n;

   (void)data;
   (void)total;
   while (additional > 0) {
      n = additional / (int)(2 * sizeof(float));
      if (n < 1) n = 1;
      if (n > BLOCK) n = BLOCK;
      mix(out, n);
      n *= (int)(2 * sizeof(float));
      if (!SDL_PutAudioStreamData(stream, out, n))
         return;
      additional -= n;
      }
}

static int open_sdl(void)
{
   SDL_AudioSpec spec;
   SDL_AudioStream *stream;

   /* interrupts and SIGTERM stay the program's */
   SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
   if (!SDL_WasInit(SDL_INIT_AUDIO) && !SDL_InitSubSystem(SDL_INIT_AUDIO))
      return 0;
   spec.format = SDL_AUDIO_F32;
   spec.channels = 2;
   spec.freq = RATE;
   stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
                                      &spec, feed, NULL);
   if (stream == NULL)
      return 0;
   if (!SDL_ResumeAudioStreamDevice(stream)) {
      SDL_DestroyAudioStream(stream);
      return 0;
      }
   return 1;
}
#endif                                  /* SDLAudio */

#ifdef OpenALAudio
#define ALBUFS          4               /* blocks that wait to be heard */

static ALCdevice *al_device;
static ALCcontext *al_context;
static pthread_t al_thread;
static pid_t al_pid;                    /* the process that has the thread */
static int al_quit;

/* the thread that gives OpenAL one block after another */
static void *al_feed(void *arg)
{
   ALuint source = 0, buf[ALBUFS], b;
   ALint n, state;
   float out[2 * BLOCK];
   short s[2 * BLOCK];
   int i, k, fresh = ALBUFS, quit = 0;

   (void)arg;
   alGenSources(1, &source);
   alGenBuffers(ALBUFS, buf);
   while (!quit) {
      n = fresh;
      if (!fresh)
         alGetSourcei(source, AL_BUFFERS_PROCESSED, &n);
      for (k = 0; k < n; k++) {
         if (fresh)
            b = buf[--fresh];
         else
            alSourceUnqueueBuffers(source, 1, &b);
         mix(out, BLOCK);
         for (i = 0; i < 2 * BLOCK; i++)
            s[i] = (short)lrintf(out[i] * 32767.0f);
         alBufferData(b, AL_FORMAT_STEREO16, s, sizeof s, RATE);
         alSourceQueueBuffers(source, 1, &b);
         }
      alGetSourcei(source, AL_SOURCE_STATE, &state);
      if (state != AL_PLAYING)
         alSourcePlay(source);
      nap(5);
      LOCK();
      quit = al_quit;
      UNLOCK();
      }
   alSourceStop(source);
   alDeleteSources(1, &source);
   alDeleteBuffers(ALBUFS, buf);
   return NULL;
}

static int open_al(void)
{
   if ((al_device = alcOpenDevice(NULL)) == NULL)
      return 0;
   al_context = alcCreateContext(al_device, NULL);
   if (al_context != NULL && alcMakeContextCurrent(al_context) &&
       pthread_create(&al_thread, NULL, al_feed, NULL) == 0) {
      al_pid = getpid();
      return 1;
      }
   alcMakeContextCurrent(NULL);
   if (al_context != NULL)
      alcDestroyContext(al_context);
   alcCloseDevice(al_device);
   return 0;
}
#endif                                  /* OpenALAudio */

static int open_device(void)
{
   static int state;                    /* 1 open, -1 none, 2 being opened */
   int mine, got;

   do {
      LOCK();
      got = state;
      mine = state == 0;
      if (mine) state = 2;
      UNLOCK();
      if (got == 2)
         nap(1);
      } while (got == 2);
   if (!mine)
      return got == 1;
   got = 0;
#ifdef SDLAudio
   got = open_sdl();
#endif                                  /* SDLAudio */
#ifdef OpenALAudio
   if (!got)
      got = open_al();
#endif                                  /* OpenALAudio */
   LOCK();
   state = got ? 1 : -1;
   UNLOCK();
   return got;
}

void uaudio_exit(void)
{
#ifdef OpenALAudio
   if (al_pid == 0 || al_pid != getpid())
      return;                           /* a child has no such thread */
   LOCK();
   al_quit = 1;
   UNLOCK();
   pthread_join(al_thread, NULL);
   alcMakeContextCurrent(NULL);
   alcDestroyContext(al_context);
   alcCloseDevice(al_device);
   al_pid = 0;
#endif                                  /* OpenALAudio */
}

/*
 * MIDI files.  One plays at a time, over and over.
 */
static int midi_handle;                 /* 0 if none plays */

#ifdef Sequencer
#ifdef __APPLE__
static MusicPlayer music_player;
static MusicSequence music_seq;
#endif

static void stop_midi_music(void)
{
#ifdef __APPLE__
   MusicPlayer player;
   MusicSequence seq;

   LOCK();
   player = music_player;
   music_player = NULL;
   seq = music_seq;
   music_seq = NULL;
   UNLOCK();
   if (player != NULL) {
      MusicPlayerStop(player);
      DisposeMusicPlayer(player);
      }
   if (seq != NULL)
      DisposeMusicSequence(seq);
#endif
#ifdef _WIN32
   mciSendString("close uniconmusic", NULL, 0, NULL);
#endif
}

#ifdef __APPLE__
static int start_midi_music(const char *path)
{
   CFURLRef url;
   UInt32 ntracks = 0, i, sz;
   MusicTrack track;
   MusicTimeStamp length;
   MusicTrackLoopInfo loop;
   MusicSequence seq = NULL, oldseq;
   MusicPlayer player = NULL, oldplayer;

   if (NewMusicSequence(&seq) != noErr) return 0;
   url = CFURLCreateFromFileSystemRepresentation(
      NULL, (const UInt8 *)path, (CFIndex)strlen(path), false);
   if (url == NULL) {
      DisposeMusicSequence(seq);
      return 0;
      }
   if (MusicSequenceFileLoad(seq, url, kMusicSequenceFile_MIDIType,
         kMusicSequenceLoadSMF_ChannelsToTracks) != noErr) {
      CFRelease(url);
      DisposeMusicSequence(seq);
      return 0;
      }
   CFRelease(url);

   MusicSequenceGetTrackCount(seq, &ntracks);
   for (i = 0; i < ntracks; i++) {
      if (MusicSequenceGetIndTrack(seq, i, &track) != noErr) continue;
      length = 0;
      sz = sizeof(length);
      MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength,
                            &length, &sz);
      if (length <= 0) continue;
      loop.loopDuration = length;
      loop.numberOfLoops = 0;
      MusicTrackSetProperty(track, kSequenceTrackProperty_LoopInfo,
                            &loop, sizeof(loop));
      }

   if (NewMusicPlayer(&player) != noErr) {
      DisposeMusicSequence(seq);
      return 0;
      }
   MusicPlayerSetSequence(player, seq);
   MusicPlayerPreroll(player);
   if (MusicPlayerStart(player) != noErr) {
      DisposeMusicPlayer(player);
      DisposeMusicSequence(seq);
      return 0;
      }

   LOCK();
   oldplayer = music_player;
   oldseq = music_seq;
   music_player = player;
   music_seq = seq;
   UNLOCK();
   if (oldplayer != NULL) {
      MusicPlayerStop(oldplayer);
      DisposeMusicPlayer(oldplayer);
      }
   if (oldseq != NULL)
      DisposeMusicSequence(oldseq);
   return 1;
}
#endif                                  /* __APPLE__ */

#ifdef _WIN32
static int start_midi_music(const char *path)
{
   char cmd[MAX_PATH + 64];

   stop_midi_music();
   if (strlen(path) >= MAX_PATH || strchr(path, '"') != NULL)
      return 0;
   sprintf(cmd, "open \"%s\" type sequencer alias uniconmusic", path);
   if (mciSendString(cmd, NULL, 0, NULL))
      return 0;
   if (mciSendString("play uniconmusic repeat", NULL, 0, NULL)) {
      stop_midi_music();
      return 0;
      }
   return 1;
}
#endif                                  /* _WIN32 */
#endif                                  /* Sequencer */

/* only the sequencer of Windows has a volume */
static int midi_set_volume(float gain)
{
#if defined(Sequencer) && defined(_WIN32)
   char cmd[64];
   int v = (int)(gain * 1000.0f + 0.5f);
   if (v < 0) v = 0;
   if (v > 1000) v = 1000;
   sprintf(cmd, "setaudio uniconmusic volume to %d", v);
   if (mciSendString(cmd, NULL, 0, NULL))
      return 0;
   return 1;
#else
   (void)gain;
   return 0;
#endif
}

static int is_midi_name(const char *path)
{
   size_t n = strlen(path);
   if (n < 4) return 0;
   return (strcasecmp(path + n - 4, ".mid") == 0) ||
          (n >= 5 && strcasecmp(path + n - 5, ".midi") == 0);
}

static struct uaudio_sound midi_a;

/* stop the one that handle names, or any if it is 0; returns whether it did */
static int midi_stop(int handle)
{
   int on;

   LOCK();
   on = midi_handle != 0 && (handle == 0 || handle == midi_handle);
   if (on)
      midi_handle = 0;
   UNLOCK();
#ifdef Sequencer
   if (on)
      stop_midi_music();
#endif                                  /* Sequencer */
   return on;
}

static int midi_play(const char *path, const struct uaudio_sound *a,
                     const char **why)
{
#ifdef Sequencer
   int handle;
#endif                                  /* Sequencer */

   midi_stop(0);
#ifdef Sequencer
   *why = "a MIDI file has no place and no pitch";
   if (a->placed || a->pitch != 1.0)
      return 0;
   *why = "the MIDI sequencer cannot play the file";
   if (!start_midi_music(path))
      return 0;
   *why = "the MIDI sequencer has no volume";
   /* macOS cannot change the volume; do not report success */
   if (a->volume != 1.0 && !midi_set_volume((float)a->volume)) {
      stop_midi_music();
      return 0;
      }
   LOCK();
   handle = midi_handle = new_handle(VOICES);
   midi_a = *a;
   midi_a.loop = 1;
   UNLOCK();
   return handle;
#else                                   /* Sequencer */
   (void)path;
   (void)a;
   *why = "no MIDI sequencer";
   return 0;
#endif                                  /* Sequencer */
}

/* the sequencer has a volume, on some systems, and nothing else */
static int midi_set(int handle, const struct uaudio_sound *a, int which)
{
   int on;

   LOCK();
   on = handle == midi_handle;
   UNLOCK();
   if (!on || (which & ~(UAUDIO_LOOP | UAUDIO_VOLUME)))
      return 0;
   if ((which & UAUDIO_LOOP) && !a->loop)
      return midi_stop(handle);
   if (which & UAUDIO_VOLUME) {
      if (!midi_set_volume((float)a->volume))
         return 0;
      LOCK();
      midi_a.volume = a->volume;
      UNLOCK();
      }
   return 1;
}

/*
 * The calls that the runtime makes
 */

/* the voice that handle names, or NULL; the mutex is held */
static struct voice *find(int handle)
{
   struct voice *v;

   if (handle < SLOTS || handle % SLOTS == VOICES)
      return NULL;
   v = &voice[handle % SLOTS];
   return v->used && v->handle == handle ? v : NULL;
}

/* give the sound v, which has its samples, to the mixer */
static int start(struct voice *v, const struct uaudio_sound *a)
{
   struct voice *to = NULL;
   int i, handle;

   v->used = 1;
   v->a = *a;
   loudness(v, v->now);
   /* h[1] is the first frame, with nothing before it */
   for (i = 0; i < 3; i++)
      advance(v);

   LOCK();
   for (i = 0; i < VOICES && to == NULL; i++)
      if (!voice[i].used)
         to = &voice[i];
   if (to == NULL) {
      /* all are taken: the oldest one that does not loop makes room */
      for (i = 0; i < VOICES; i++)
         if (!voice[i].a.loop && (to == NULL || voice[i].handle < to->handle))
            to = &voice[i];
      if (to == NULL) {
         UNLOCK();
         drop(v);
         return 0;
         }
      drop(to);
      }
   handle = v->handle = new_handle((int)(to - voice));
   *to = *v;
   UNLOCK();
   return handle;
}

int uaudio_play(const char *path, const struct uaudio_sound *a,
                const char **why)
{
   struct voice v;

   if (is_midi_name(path))
      return midi_play(path, a, why);
   *why = "no audio device";
   memset(&v, 0, sizeof v);
   if (!open_device() || !read_sound(&v, path, why))
      return 0;
   *why = "too many sounds";
   return start(&v, a);
}

int uaudio_play_samples(float *pcm, long n, const struct uaudio_sound *a,
                        const char **why)
{
   struct voice v;

   *why = "no audio device";
   if (!open_device()) {
      free(pcm);
      return 0;
      }
   *why = "too many sounds";
   memset(&v, 0, sizeof v);
   v.pcm = pcm;
   v.frames = n;
   v.channels = 1;
   v.rate = a->rate;
   return start(&v, a);
}

int uaudio_get(int handle, struct uaudio_sound *a)
{
   struct voice *v;
   int ok = 0;

   LOCK();
   if (handle != 0 && handle == midi_handle) {
      *a = midi_a;
      ok = 1;
      }
   else if ((v = find(handle)) != NULL) {
      *a = v->a;
      ok = 1;
      }
   UNLOCK();
   return ok;
}

int uaudio_set(int handle, const struct uaudio_sound *a, int which)
{
   struct voice *v;
   int ok = 0;

   if (handle % SLOTS == VOICES)
      return midi_set(handle, a, which);
   LOCK();
   if ((v = find(handle)) != NULL) {
      if (which & UAUDIO_LOOP)          /* off, it plays to its end */
         v->a.loop = a->loop;
      if (which & UAUDIO_VOLUME)
         v->a.volume = a->volume;
      if (which & UAUDIO_PITCH)
         v->a.pitch = a->pitch;
      if (which & UAUDIO_REACH)
         v->a.reach = a->reach;
      if (which & UAUDIO_AT) {
         v->a.placed = a->placed;
         memcpy(v->a.at, a->at, sizeof v->a.at);
         }
      ok = 1;
      }
   UNLOCK();
   return ok;
}

void uaudio_listen(int window, const double *eye, const double *right)
{
   int i;

   LOCK();
   for (i = 0; i < VOICES; i++)
      if (voice[i].used && voice[i].a.window == window) {
         memcpy(voice[i].a.eye, eye, sizeof voice[i].a.eye);
         memcpy(voice[i].a.right, right, sizeof voice[i].a.right);
         }
   UNLOCK();
}

/* the mutex is held */
static void end_voice(struct voice *v)
{
   v->handle = 0;
   v->a.loop = 0;
   v->ending = 1;
}

int uaudio_stop(int handle)
{
   struct voice *v;
   int ok = 0;

   if (handle % SLOTS == VOICES)
      return midi_stop(handle);
   LOCK();
   if ((v = find(handle)) != NULL) {
      end_voice(v);
      ok = 1;
      }
   UNLOCK();
   return ok;
}

void uaudio_stop_loops(void)
{
   int i;

   midi_stop(0);
   LOCK();
   for (i = 0; i < VOICES; i++)
      if (voice[i].used && voice[i].a.loop)
         end_voice(&voice[i]);
   UNLOCK();
}

/*
 * Attributes
 */

void uaudio_defaults(struct uaudio_sound *a)
{
   memset(a, 0, sizeof *a);
   a->volume = a->pitch = 1.0;
   a->rate = 44100.0;
   a->reach = 8.0;
   a->right[0] = 1.0;
}

/*
 * Put the number s in *v and return which, or -1 if it is no number, -2 if
 * it is not from lo to hi.
 */
static int number(const char *s, double lo, double hi, double *v, int which)
{
   char *end;
   double d = strtod(s, &end);

   if (end == s || *end != '\0')
      return -1;
   if (!(d >= lo && d <= hi))
      return -2;
   *v = d;
   return which;
}

/* 1 for on, 0 for off, -1 for neither */
static int onoff(const char *s)
{
   static const char *on[] = {"on", "yes", "true", "1"};
   static const char *off[] = {"off", "no", "false", "0"};
   int i;

   for (i = 0; i < 4; i++)
      if (!strcasecmp(s, on[i]))
         return 1;
      else if (!strcasecmp(s, off[i]))
         return 0;
   return -1;
}

int uaudio_attr(const char *spec, struct uaudio_sound *a)
{
   const char *val = strchr(spec, '=');
   char name[8], *end;
   size_t n = val == NULL ? strlen(spec) : (size_t)(val - spec);
   int i, outside = 0;

   if (n >= sizeof name)
      return 0;
   memcpy(name, spec, n);
   name[n] = '\0';
   if (!strcasecmp(name, "loop")) {
      a->loop = val == NULL ? 1 : onoff(val + 1);
      return a->loop < 0 ? -1 : UAUDIO_LOOP;
      }
   if (val++ == NULL)
      return 0;
   if (!strcasecmp(name, "volume"))
      return number(val, 0.0, 1.0, &a->volume, UAUDIO_VOLUME);
   if (!strcasecmp(name, "pitch"))
      return number(val, 0.01, 100.0, &a->pitch, UAUDIO_PITCH);
   if (!strcasecmp(name, "rate"))
      return number(val, 1.0, 1e6, &a->rate, UAUDIO_RATE);
   if (!strcasecmp(name, "reach"))
      return number(val, 1e-9, 1e30, &a->reach, UAUDIO_REACH);
   if (!strcasecmp(name, "at")) {
      if (onoff(val) == 0) {
         a->placed = 0;
         return UAUDIO_AT;
         }
      for (i = 0; i < 3; i++) {
         a->at[i] = strtod(val, &end);
         if (end == val || *end != (i < 2 ? ',' : '\0'))
            return -1;
         if (!(fabs(a->at[i]) <= 1e30))
            outside = 1;
         val = end + 1;
         }
      if (outside)
         return -2;
      a->placed = 1;
      return UAUDIO_AT;
      }
   return 0;
}

#else                                   /* UAudio */
/* a translation unit has something in it */
typedef int uaudio_none;
#endif                                  /* UAudio */
