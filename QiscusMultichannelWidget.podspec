Pod::Spec.new do |s|

s.name         = "QiscusMultichannelWidget"

s.version      = "2.4.3"

s.summary      = "Customer Chat integration."

s.homepage     = "http://qiscus.com"
# s.screenshots  = "www.example.com/screenshots_1.gif", "www.example.com/screenshots_2.gif"

s.license      = "MIT"

s.author       = { "arief@qiscus.co" => "arief@qiscus.co" }

s.platform     = :ios, "15.0"
s.swift_version = '4.2'
s.source       = { :git => "https://github.com/qiscus/qiscus-multichannel-widget-ios", :tag => "#{s.version}" }

s.source_files  = "QiscusMultichannelWidget", "Source/QiscusMultichannelWidget/**/*.{h,m,swift,xib}"

s.resources = "Source/QiscusMultichannelWidget/**/*.xcassets"
s.resource_bundles = {
    'QiscusMultichannelWidget' => ['Source/QiscusMultichannelWidget/**/*.{lproj,xib,xcassets,imageset,png}']
}

s.framework		= 'UIKit', 'AVFoundation'
s.requires_arc	= false

s.dependency 'Alamofire'
s.dependency 'AlamofireImage'
s.dependency 'SwiftyJSON'
# CocoaPods is deprecated: trunk is read-only since 2 Dec 2026, so QiscusCore 3.0.0-beta.24
# (and QiscusRealtime 1.10.0) are not on trunk. Install with Swift Package Manager (see README).
s.dependency 'QiscusCore', '3.0.0-beta.24'
s.dependency 'SDWebImage'
s.dependency 'SDWebImageWebPCoder'
#s.dependency 'CropViewController'
end
