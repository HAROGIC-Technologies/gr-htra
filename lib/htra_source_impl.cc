
#include "htra_source_impl.h"
#include <boost/thread/thread.hpp>
#include <chrono>
#include <functional>
#include <gnuradio/io_signature.h>
#include <iostream>
#include <cstring>
#include <atomic>

namespace gr {
namespace htra_device {

// helper: trim whitespace
static inline std::string trim(const std::string &s) {
    size_t start = s.find_first_not_of(" \t\n\r");
    if (start == std::string::npos) return "";
    size_t end = s.find_last_not_of(" \t\n\r");
    return s.substr(start, end - start + 1);
}

// helper: strip surrounding single or double quotes if present
// HTRA API status codes: 0 is success, APIRETVAL_WARNING_* mean the call still did its
// job, APIRETVAL_ERROR_* (and the 10000+ network/socket codes) mean it failed. Codes this
// header doesn't know (newer libraries add warnings) are treated as warnings so a device
// that works keeps working.
static bool htra_is_error(int status)
{
    if (status >= 10000) return true;
    switch (status) {
    case APIRETVAL_ERROR_BusOpenFailed:
    case APIRETVAL_ERROR_RFACalFileIsMissing:
    case APIRETVAL_ERROR_IFACalFileIsMissing:
    case APIRETVAL_ERROR_DeviceConfigFileIsMissing:
    case APIRETVAL_ERROR_DeviceSpecFileIsMissing:
    case APIRETVAL_ERROR_UpdateStrategyFailed:
    case APIRETVAL_ERROR_BusError:
    case APIRETVAL_ERROR_BusDataError:
    case APIRETVAL_ERROR_BusDownLoad:
    case APIRETVAL_ERROR_ExecuteUpdateError:
    case APIRETVAL_ERROR_FirmwareEraseError:
    case APIRETVAL_ERROR_FirmwareDownloadError:
    case APIRETVAL_ERROR_UpdateExitError:
    case APIRETVAL_ERROR_SysPowerMode_ParamOutRange:
    case APIRETVAL_ERROR_SysPowerMode_UpdateFailed:
    case APIRETVAL_ERROR_IQCalFileIsMissing:
    case APIRETVAL_ERROR_QueryResultsIncorrect:
    case APIRETVAL_ERROR_ADCState:
    case APIRETVAL_ERROR_Options_Missing:
    case APIRETVAL_ERROR_CableLossFileIsMissing:
    case APIRETVAL_ERROR_ParamOutRange:
    case APIRETVAL_ERROR_FunctionInternalError:
    case APIRETVAL_ERROR_DecimateFactorOutRange:
    case APIRETVAL_ERROR_IQSDataFormatError:
        return true;
    default:
        return false;
    }
}

static void htra_check(int status, const char* call)
{
    if (htra_is_error(status))
        throw std::runtime_error(std::string(call) + " failed with status " + std::to_string(status));
    if (status != 0)
        std::cerr << call << " returned warning " << status << std::endl;
}

static inline std::string strip_surrounding_quotes(const std::string &s) {
    if (s.size() >= 2) {
        if ((s.front() == '\'' && s.back() == '\'') ||
            (s.front() == '\"' && s.back() == '\"')) {
            return s.substr(1, s.size() - 2);
        }
    }
    return s;
}

htra_source::sptr htra_source::make(
    const std::string& device_type,int device_num,const std::string& device_ip,double center_freq,double sample_rate, DecimationFactor decim_factor, float ref_level,const std::string& data_format)
{
    return gnuradio::make_block_sptr<htra_source_impl>(
        device_type, device_num, device_ip, center_freq, sample_rate, decim_factor, ref_level, data_format);
}

htra_source_impl::htra_source_impl(const std::string& device_type,int device_num,const std::string& device_ip,double center_freq,double sample_rate, DecimationFactor decim_factor, float ref_level,const std::string& data_format)
    : gr::sync_block("htra_source",
          gr::io_signature::make(0, 0, 0),
          gr::io_signature::make(1, 1, sizeof(gr_complex))),
      d_device(nullptr),
      d_center_freq(center_freq),
      d_sample_rate(sample_rate),
      d_decim_factor(decim_factor),
      d_ref_level(ref_level),
      d_rx_thread_running(false),
      d_valid_data_count(0),
      d_read_index(0),
      d_write_index(0),
      d_resyncing(false),
      d_device_num(device_num),
      d_boot_profile(),  // value-initialise: Device_Open reads the whole struct, and only
      d_boot_info()      // some fields are set below
{
    //Initialize Device
    d_boot_profile.DevicePowerSupply = USBPortAndPowerPort; 

    //Dynamically configure according to the device_type parameter passed from GRC.
    if (device_type == "USB") {
	d_boot_profile.PhysicalInterface = USB;
	int Status = Device_Open(&d_device, d_device_num, &d_boot_profile, &d_boot_info);
	std::cerr << "USB device opened with status: " << Status << std::endl;
	// Missing-calibration-file "errors" (-3..-7, -43, -48) still leave an open device, so only
	// a failed bus open or a network error is fatal here.
	if (Status == APIRETVAL_ERROR_BusOpenFailed || Status >= 10000)
	    throw std::runtime_error("Device_Open (USB) failed with status " + std::to_string(Status));
    } else if (device_type == "ETH") {
	d_boot_profile.PhysicalInterface = ETH;
	d_boot_profile.ETH_IPVersion = IPv4;
	d_boot_profile.ETH_RemotePort = 5000;
	d_boot_profile.ETH_ReadTimeOut = 5000;

	std::string ip_clean = trim(device_ip);
	ip_clean = strip_surrounding_quotes(ip_clean);
	int ip1, ip2, ip3, ip4;
	if (sscanf(ip_clean.c_str(), "%d.%d.%d.%d", &ip1, &ip2, &ip3, &ip4) != 4) {
    	throw std::runtime_error("Invalid IP address format");
	}
	d_boot_profile.ETH_IPAddress[0] = ip1;
 	d_boot_profile.ETH_IPAddress[1] = ip2;
	d_boot_profile.ETH_IPAddress[2] = ip3;
	d_boot_profile.ETH_IPAddress[3] = ip4;

	int Status = Device_Open(&d_device, 0, &d_boot_profile, &d_boot_info);
	std::cerr << "ETH device opened with status: " << Status << std::endl;
	if (Status == APIRETVAL_ERROR_BusOpenFailed || Status >= 10000)
	    throw std::runtime_error("Device_Open (ETH) failed with status " + std::to_string(Status));
    } else {
	throw std::runtime_error("Unknown device type");
    }

    
    //Initialize IQS Profile
    int Status = IQS_ProfileDeInit(&d_device, &IQS_ProfileIn);
    std::cerr << "IQS_ProfileDeInit status: " << Status << std::endl;
    try {
        htra_check(Status, "IQS_ProfileDeInit");
    
        IQS_ProfileIn.CenterFreq_Hz = d_center_freq;
        IQS_ProfileIn.RefLevel_dBm = d_ref_level;
        IQS_ProfileIn.DecimateFactor = static_cast<int>(d_decim_factor);
    
        if(data_format=="Complex16bit"){
            IQS_ProfileIn.DataFormat = Complex16bit;
        } else if(data_format=="Complex8bit"){
            IQS_ProfileIn.DataFormat = Complex8bit;
        } else if(data_format=="Complex32bit"){
            IQS_ProfileIn.DataFormat = Complex32bit;
        } else {
            throw std::runtime_error("Unsupported data format");
        }

    
        IQS_ProfileIn.TriggerSource = Bus;
        IQS_ProfileIn.TriggerMode = Adaptive;
        IQS_ProfileIn.NativeIQSampleRate_SPS = d_sample_rate;
        IQS_ProfileIn.BusTimeout_ms=5000;

        Status = IQS_Configuration(&d_device, &IQS_ProfileIn, &d_profile_out, &d_stream_info);
        htra_check(Status, "IQS_Configuration");
        std::cerr << "Native Sampling Rate: " << d_profile_out.NativeIQSampleRate_SPS << std::endl;
        std::cerr << "DecimateFactor: " << d_profile_out.DecimateFactor << std::endl;
        std::cerr << "IQSampleRate: " << d_stream_info.IQSampleRate << std::endl;
    

        // Allocate Ring Buffer
        d_ring_buffer.resize(32484*128); 
    
        //Trigger Start of Acquisition
        Status = IQS_BusTriggerStart(&d_device);
        std::cerr << "IQS_BusTriggerStart status: " << Status << std::endl;
        htra_check(Status, "IQS_BusTriggerStart");
    } catch (...) {
        Device_Close(&d_device);  // don't leave the device open behind a failed constructor
        throw;
    }

    // Start data acquisition stream
    activateStream();
}

//Reconfig
// Apply a settings change: stop the RX thread from producing, reconfigure the device
// with the RX thread locked out of the API, then let streaming resume.
void htra_source_impl::reconfigure(const char* what, const std::function<void()>& apply)
{
    {
        std::lock_guard<std::mutex> lock(d_buffer_mutex);
        d_resyncing = true;
        d_config_gen++;
        d_valid_data_count = 0;
        d_read_index = 0;
        d_write_index = 0;
    }
    d_buffer_cv.notify_all();

    {
        std::lock_guard<std::mutex> device_lock(d_device_mutex);
        apply();
        int status = IQS_Configuration(&d_device, &IQS_ProfileIn, &d_profile_out, &d_stream_info);
        std::cerr << "[" << what << "] Reconfig status: " << status
                  << " CenterFreq_Hz: " << d_profile_out.CenterFreq_Hz
                  << " NativeIQSampleRate_SPS: " << d_profile_out.NativeIQSampleRate_SPS
                  << " DecimateFactor: " << d_profile_out.DecimateFactor
                  << " RefLevel_dBm: " << d_profile_out.RefLevel_dBm << std::endl;
        IQS_BusTriggerStart(&d_device);
    }

    {
        std::lock_guard<std::mutex> lock(d_buffer_mutex);
        d_resyncing = false;
    }
    d_buffer_cv.notify_all();
}

void htra_source_impl::set_sample_rate(double rate)
{
    reconfigure("Native Sampling Rate", [&]() {
        d_sample_rate = rate;
        IQS_ProfileIn.NativeIQSampleRate_SPS = d_sample_rate;
    });
}

void htra_source_impl::set_center_freq(double freq)
{
    reconfigure("CenterFreq", [&]() {
        d_center_freq = freq;
        IQS_ProfileIn.CenterFreq_Hz = d_center_freq;
    });
}

void htra_source_impl::set_ref_level(float level)
{
    reconfigure("RefLevel", [&]() {
        d_ref_level = level;
        IQS_ProfileIn.RefLevel_dBm = d_ref_level;
    });
}

void htra_source_impl::set_decim_factor(DecimationFactor decim)
{
    reconfigure("DecimateFactor", [&]() {
        d_decim_factor = decim;
        IQS_ProfileIn.DecimateFactor = static_cast<int>(d_decim_factor);
    });
}

htra_source_impl::~htra_source_impl()
{
    deactivateStream();
    Device_Close(&d_device); 
}

bool htra_source_impl::start()
{
    activateStream();
    return true;
}

bool htra_source_impl::stop()
{
    deactivateStream();
    return true;
}

int htra_source_impl::activateStream()
{
    if (d_rx_thread_running) return 0;  // Do not start if already running
    if (d_rx_thread.joinable()) d_rx_thread.join();  // a previous thread that has exited
    d_rx_thread_running = true;
    d_rx_thread = std::thread(&htra_source_impl::_rx_thread, this);
    return 0;
}

// Stop data acquisition stream
int htra_source_impl::deactivateStream()
{
    {
        // Clear the flag under the mutex so a waiter can't miss the wake-up.
        std::lock_guard<std::mutex> lock(d_buffer_mutex);
        d_rx_thread_running = false;
    }
    d_buffer_cv.notify_all(); 
    // Join even if the thread already cleared the flag itself, so a finished thread
    // is never left joinable (destroying a joinable std::thread calls std::terminate).
    if (d_rx_thread.joinable()) {
        d_rx_thread.join(); 
    }
    return 0;
}


// Unrecoverable device error in the RX thread: stop acquisition and let work() end the
// flowgraph (WORK_DONE) instead of killing the whole process with std::exit().
void htra_source_impl::rx_fatal(const char* what, int status)
{
    std::cerr << "htra_source: " << what << " failed with status " << status
              << ", stopping acquisition" << std::endl;
    {
        std::lock_guard<std::mutex> lock(d_buffer_mutex);
        d_rx_thread_running = false;
    }
    d_buffer_cv.notify_all();
}

//Data Acquisition Thread
void htra_source_impl::_rx_thread()
{
    const size_t BLOCKS_PER_FETCH = 8;
    std::vector<std::complex<float>> buffer;
    int Status = 0;
    bool flag=true;
    while (d_rx_thread_running) {
        uint64_t batch_gen;
    	{
            std::unique_lock<std::mutex> lock(d_buffer_mutex);
            d_buffer_cv.wait(lock, [this]() {
                return (!d_resyncing && d_rx_thread_running) || !d_rx_thread_running;
            });

            if (!d_rx_thread_running)
                break;
            // Remember which configuration this batch belongs to. If a retune or a
            // resync happens while we are fetching, the batch is stale and is dropped.
            batch_gen = d_config_gen;
        }

        // Start every batch empty and append only packets that were actually received,
        // so a failed or skipped read can't leave zeros or the previous batch's samples
        // in the output.
        buffer.clear();

        for(int t = 0 ; t < BLOCKS_PER_FETCH && d_rx_thread_running ; t++){
            {
        	std::unique_lock<std::mutex>  inner_lock(d_buffer_mutex);
        	if (d_resyncing) break; 
    	    }
        
            // Hold the device for this read, any recovery, and the copy-out of the packet
            // (AlternIQStream points into the API's buffer). Released at the end of the
            // iteration; setters raise d_resyncing first, so this loop yields to them.
            std::unique_lock<std::mutex> device_lock(d_device_mutex);
            Status = IQS_GetIQStream_PM1(&d_device, &d_iq_stream); // Acquire data from device
            if(flag){
            	std::cerr << "d_iq_stream.IQS_ScaleToV: " << d_iq_stream.IQS_ScaleToV << std::endl;
            	flag=false;
            }
            if(Status==-1){
                rx_fatal("IQS_GetIQStream_PM1", Status);
                return;
            }
            if(Status==10060||Status==10054||Status==10062){
                std::cerr << "IQS_GetIQStream_PM1 status: " << Status << std::endl;
                Device_Close(&d_device);
                Status = Device_Open(&d_device, d_device_num, &d_boot_profile, &d_boot_info);
                std::cerr << "Device_Open Status: " << Status << std::endl;
                if(Status == APIRETVAL_ERROR_BusOpenFailed || Status >= 10000){
                    rx_fatal("Device_Open (reconnect)", Status);
                    return;
                } 
                Status = IQS_Configuration(&d_device, &IQS_ProfileIn, &d_profile_out, &d_stream_info);
                std::cerr << "IQS_Configuration Status: " << Status << std::endl;
                if(htra_is_error(Status)){
                    rx_fatal("IQS_Configuration (reconnect)", Status);
                    return;
                }
                // With TriggerSource = Bus nothing is acquired until the trigger is restarted;
                // without this the next read waits out a full bus timeout.
                IQS_BusTriggerStart(&d_device);
                continue;
            }
            if (Status==-10) {
            	std::cerr << "IQS_GetIQStream_PM1 status: " << Status << std::endl;
            	// Device returns -10, indicating desync. Reset buffer:
	    	// Both write and read positions start from the beginning.
                {
                    std::lock_guard<std::mutex> lock(d_buffer_mutex);
                    d_resyncing = true;
                    d_config_gen++;
                    d_valid_data_count = 0;
                    d_read_index = 0;
                    d_write_index = 0;
                }
                d_buffer_cv.notify_all();

                Status = IQS_Configuration(&d_device, &IQS_ProfileIn, &d_profile_out, &d_stream_info);
                std::cerr << "IQS_Configuration Status: " << Status << std::endl;
                if(Status!=0){
                    Device_Close(&d_device);  // release the old handle before opening a new one
                    Status = Device_Open(&d_device, d_device_num, &d_boot_profile, &d_boot_info);
                    std::cerr << "Device_Open Status: " << Status << std::endl;
                    if(Status == APIRETVAL_ERROR_BusOpenFailed || Status >= 10000){
                        rx_fatal("Device_Open (resync)", Status);
                        return;
                    }
                    Status = IQS_Configuration(&d_device, &IQS_ProfileIn, &d_profile_out, &d_stream_info);
                    std::cerr << "IQS_Configuration Status: " << Status << std::endl;
                    if(htra_is_error(Status)){
                        rx_fatal("IQS_Configuration (resync)", Status);
                        return;
                    }
                }
                IQS_BusTriggerStart(&d_device);

                {
                    std::lock_guard<std::mutex> lock(d_buffer_mutex);
                    d_resyncing = false;  
                }
                continue;
            }

            if (Status==-12) {
                std::cerr << "Overflow: " << Status << std::endl;
            }
            if (htra_is_error(Status)) {
                // The read failed, so d_iq_stream doesn't hold a new packet. Don't convert it.
                std::cerr << "IQS_GetIQStream_PM1 status: " << Status << " (packet skipped)" << std::endl;
                continue;
            }

            // Store acquired data into buffer
            size_t packetSamples = d_iq_stream.IQS_StreamInfo.PacketSamples; 
            if (packetSamples == 0) continue;
            
            const size_t base_idx = buffer.size();
            buffer.resize(base_idx + packetSamples);

            switch (d_iq_stream.IQS_Profile.DataFormat) {
                case Complex8bit: {
                    int8_t* iq8 = reinterpret_cast<int8_t*>(d_iq_stream.AlternIQStream);
                    for (size_t i = 0; i < packetSamples; ++i) {
                        buffer[i + base_idx].real(iq8[2*i]*d_iq_stream.IQS_ScaleToV);
                        buffer[i + base_idx].imag(iq8[2*i+1]*d_iq_stream.IQS_ScaleToV);
                    }
                    break;
                }
                case Complex16bit: {
                    int16_t* iq16 = reinterpret_cast<int16_t*>(d_iq_stream.AlternIQStream);
                    for (size_t i = 0; i < packetSamples; ++i) {
                        buffer[i + base_idx].real(iq16[2*i]*d_iq_stream.IQS_ScaleToV);
                        buffer[i + base_idx].imag(iq16[2*i+1]*d_iq_stream.IQS_ScaleToV);
                    }
                    break;
                }
                case Complex32bit: {
                    int32_t* iq32 = reinterpret_cast<int32_t*>(d_iq_stream.AlternIQStream);
                    for (size_t i = 0; i < packetSamples; ++i) {
                        buffer[i + base_idx].real(iq32[2*i]*d_iq_stream.IQS_ScaleToV);
                        buffer[i + base_idx].imag(iq32[2*i+1]*d_iq_stream.IQS_ScaleToV);
                    }
                    break;
                }
                default:
                    std::cerr << "Unsupported IQ format: " << d_iq_stream.IQS_Profile.DataFormat << std::endl;
                    buffer.resize(base_idx);
                    continue;
            }
        }


        size_t actual_filled = buffer.size();
        if (actual_filled == 0) continue;

        {
            std::lock_guard<std::mutex> lock(d_buffer_mutex);
            if (d_resyncing || d_config_gen != batch_gen) continue;  // stale batch

	    // When the ring buffer is full, reset read and write indices to restart from the beginning.
            if (d_valid_data_count + actual_filled > d_ring_buffer.size()) {
                std::cerr << "T";
                d_valid_data_count = 0;
                d_read_index = 0;
                d_write_index = 0;
            }
	    
	    // Write acquired IQ data into the ring buffer.
            size_t space_to_end = d_ring_buffer.size() - d_write_index;
            if (buffer.size() <= space_to_end) {
                std::copy(buffer.begin(), buffer.end(), d_ring_buffer.begin() + d_write_index);
            } else {
                std::copy(buffer.begin(), buffer.begin() + space_to_end, d_ring_buffer.begin() + d_write_index);
                std::copy(buffer.begin() + space_to_end, buffer.end(), d_ring_buffer.begin());
            }

            d_write_index = (d_write_index + buffer.size()) % d_ring_buffer.size();
            d_valid_data_count += buffer.size();
        }

	// Notify main thread that data is available
        d_buffer_cv.notify_one(); 
}
}
int htra_source_impl::work(int noutput_items,
        gr_vector_const_void_star &input_items,
        gr_vector_void_star &output_items)
{
    gr_complex* out = (gr_complex*) output_items[0];
    // Wait for available data in the buffer before forwarding it to downstream processing modules.
    std::unique_lock<std::mutex> lock(d_buffer_mutex);
    // Wake up regularly so the scheduler can interrupt this thread on stop(). A plain
    // wait() would block forever if the device stops delivering data, and
    // top_block::stop()/wait() would never return.
    while (!d_buffer_cv.wait_for(lock, std::chrono::milliseconds(100), [this, noutput_items]() {
               return (!d_resyncing && d_valid_data_count >= (size_t)noutput_items) || !d_rx_thread_running;
           })) {
        boost::this_thread::interruption_point();
    }

   
    if (!d_rx_thread_running && d_valid_data_count < noutput_items) {
        return WORK_DONE; 
    }
    
    // Retrieve data from the ring buffer and pass it to the downstream block.
    size_t space_to_end = d_ring_buffer.size() - d_read_index;
    if (noutput_items <= space_to_end) {
        std::copy(d_ring_buffer.begin() + d_read_index,d_ring_buffer.begin() + d_read_index + noutput_items,out);
    } else {
        std::copy(d_ring_buffer.begin() + d_read_index,d_ring_buffer.end(),out);
        std::copy(d_ring_buffer.begin(), d_ring_buffer.begin() + (noutput_items - space_to_end),out + space_to_end);
    }

    d_read_index = (d_read_index + noutput_items) % d_ring_buffer.size();
    d_valid_data_count -= noutput_items;

    return noutput_items;
}

// Convert to basic block
gr::basic_block_sptr htra_source_impl::to_basic_block()
{
    return shared_from_this();
}

} // namespace htra_device
} // namespace gr


