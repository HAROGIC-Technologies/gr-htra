#ifndef INCLUDED_HTRA_DEVICE_API_H
#define INCLUDED_HTRA_DEVICE_API_H

#include <gnuradio/attributes.h>

#ifdef gnuradio_htra_device_EXPORTS
#define HTRA_DEVICE_API __GR_ATTR_EXPORT
#else
#define HTRA_DEVICE_API __GR_ATTR_IMPORT
#endif

#endif /* INCLUDED_HTRA_DEVICE_API_H */
