#pragma once

#include <gst/gst.h>

#include <initializer_list>

inline GstElement* AddSteadyPitch(GstBin* bin, GstElement* next) {
  GstElement* convert = gst_element_factory_make("audioconvert", NULL);
  GstElement* tempo = gst_element_factory_make("scaletempo", NULL);
  GstElement* after = gst_element_factory_make("audioconvert", NULL);
  GstElement* resample = gst_element_factory_make("audioresample", NULL);
  if (!convert || !tempo || !after || !resample) {
    for (GstElement* element : {convert, tempo, after, resample}) {
      if (element) gst_object_unref(gst_object_ref_sink(element));
    }
    return next;
  }
  gst_bin_add_many(bin, convert, tempo, after, resample, NULL);
  gst_element_link_many(convert, tempo, after, resample, next, NULL);
  return convert;
}
