//
//  QismoManager2.swift
//  QiscusMultichannelWidget
//
//  Created by Rahardyan Bisma on 16/07/20.
//

#if os(iOS)
import UIKit
#endif
import Foundation
import QiscusCore
import SwiftyJSON
import UserNotifications

class QismoManager {
    
    static let shared : QismoManager = QismoManager()
    
    var appID: String = ""
    private var userID : String = ""
    private var username : String = ""
    private var avatarUrl: String = ""
    private var userProperties : [[String:Any]]? = nil
    
    var network : QismoNetworkManager!
    var qiscus : QiscusCore!
    var qismoInterceptor : QismoInterceptorDelegate?
    var qiscusServer = QiscusServer(url: URL(string: "https://api3.qiscus.com")!, realtimeURL: "", realtimePort: 80)
    var deviceToken : String = "" // save device token for 1st time or before login
    var isDevelopment : Bool = false
    let imageCache = NSCache<NSString, UIImage>()
    var automaticSendMessage : String = ""
    var automaticSendMessageModel : QMessage? = nil
    var manualSendMessage : String = ""
    /// bumped by clear() and by every login: a pending clear never clears a later login
    private var clearGeneration = 0
    /// clear() was called and waits for the device token removal
    private(set) var isClearingUser = false
    /// set by clear() until the session was cleared: a clear that the app did not live to finish
    /// is finished on the next setup()
    private var pendingClearKey: String { return "qismo_pending_clear_user_\(self.appID)" }
    
    func setUser(id: String, username: String, avatarUrl: String = "", userProperties :  [[String:Any]]? = nil) {
        self.userID = id
        self.username = username
        self.avatarUrl = avatarUrl
        self.userProperties = userProperties
    }
    
    func getUser() -> QAccount?{
        // clearUser() was called: the session is cleared once the device token removal answered
        if self.isClearingUser { return nil }
        return self.qiscus.getUserData()
    }
    
    
    func clear() {
        // The session is cleared once the device token removal answered, so the previous
        // customer stops getting pushes on this device:
        // - QiscusCore 3.0.0-beta.24 read the user token when it built a request (after a hop,
        //   and after the first /config when it had not loaded yet), so a removal followed by
        //   clearUser() went out without a token. 3.0.0-beta.25 takes the token when the call is made, which fixes that.
        // - It still does not order the requests: with refresh token on, clearUser() first calls
        //   the server logout (which ends the user token), and that call can reach the server
        //   before the removal, which then fails. Waiting for the removal answer keeps the order.
        // The state below is changed by main thread callbacks only.
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.clear() }
            return
        }
        self.clearGeneration += 1
        let generation = self.clearGeneration
        let core: QiscusCore = self.qiscus
        self.isClearingUser = true
        let pendingKey = self.pendingClearKey
        UserDefaults.standard.set(true, forKey: pendingKey)
        let clearSession: () -> Void = { [weak self] in
            guard let self = self, self.clearGeneration == generation else { return }
            // runs once (answer, error or fallback)
            self.clearGeneration += 1
            let clearing = self.clearGeneration
            // with refresh token on, QiscusCore clears the session after its logout call answered:
            // the user stays hidden (and the flag stays) until then, unless a login came first
            core.clearUser { [weak self] (error) in
                print("Qiscus clear user succeeded")
                guard let self = self, self.clearGeneration == clearing else { return }
                self.isClearingUser = false
                UserDefaults.standard.removeObject(forKey: pendingKey)
            }
        }
        self.remove(deviceToken: self.deviceToken, isDevelopment: self.isDevelopment, onSuccess: { (success) in
            clearSession()
        }) { (error) in
            clearSession()
        }
        // never keep the session when the removal does not answer
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            clearSession()
        }
        
        //self.userID = ""
        self.username = ""
        self.userProperties = nil
        
        SharedPreferences.removeRoomId()
        //SharedPreferences.removeQiscusAccount()
        SharedPreferences.removeChannelId()
        SharedPreferences.removeExtrasMultichannelConfig()
    }
    
    func setup(appID: String, server : QiscusServer? = nil) {
        self.appID = appID
        self.qiscus = QiscusCore()
        self.qiscus.enableDebugMode(value: true)
        self.qiscus.connectionDelegate = self
        self.qiscus.setup(AppID: appID)
        
        // clearUser() was called but the app ended before the session was cleared (a clear still
        // running in this process finishes by itself)
        if !self.isClearingUser, UserDefaults.standard.bool(forKey: self.pendingClearKey) {
            UserDefaults.standard.removeObject(forKey: self.pendingClearKey)
            self.qiscus.clearUser { (error) in
                print("Qiscus clear user succeeded")
            }
        }
        
        self.network = QismoNetworkManager(qiscusCore: self.qiscus)
        if let _server = server {
            self.qiscusServer = _server
        }
        
        if !self.isClearingUser, let user = self.qiscus.getUserData() {
           // _ = self.qiscus.connect(delegate: self)
            self.setUser(id: user.id, username: user.name, avatarUrl: user.avatarUrl.absoluteString, userProperties: self.userProperties)
        }
    }
    
    func initiateChat(withTitle title: String, andSubtitle subtitle: String, userId: String? = nil, username: String? = nil,avatar: String? = nil, extras: String? = nil, callback: @escaping (UIViewController) -> Void)  {

        var userId =  userId ?? self.userID
        var local = ""
        
        if var id =  SharedPreferences.getQiscusAccount(){
            if (id.contains("_")){
                let fullId = id.split(separator: "_")
                
                let accountSplit = fullId[1]
                
                local = String(accountSplit)
            }else{
                local = id
            }
        }else{
            local = userId ?? self.userID
        }
        
        
        if local.lowercased() == userId.lowercased() {
            userId = local.lowercased()
        }else{
            SharedPreferences.removeQiscusAccount()
            SharedPreferences.removeSessionId()
            SharedPreferences.removeSecureId()
        }
        
            var param = [
                "app_id"            : appID,
                "user_id"           : userId,
                "name"              : username ?? self.username,
                "avatar"            : avatar ?? self.avatarUrl,
                "nonce"             : "",
                ] as [String : Any]
            
            if let userProperties = self.userProperties {
                param["user_properties"] = userProperties
            }
            
            if let extras = extras {
                if !extras.isEmpty{
                    param["extras"] = extras
                }
            }
            
            if let channelId = SharedPreferences.getChannelId() {
                if channelId != 0{
                    param["channel_id"] = channelId
                }
            }
        
            if let isSecure = SharedPreferences.getIsSecure() {
                if isSecure != 0{
                    
                    if let getSessionId = SharedPreferences.getSessionId(){
                        if getSessionId.lowercased() != "<null>".lowercased(){
                            param["session_id"] = getSessionId
                            
                            initChat(param: param, title: title, subtitle: subtitle) { ui in
                                callback(ui)
                            }
                        }
                    }
                }else{
                    initChat(param: param, title: title, subtitle: subtitle) { ui in
                        callback(ui)
                    }
                }
            }else{
                initChat(param: param, title: title, subtitle: subtitle) { ui in
                    callback(ui)
                }
            }
            
            
       // }
    }
    
    private func initChat(param : [String : Any], title : String, subtitle : String, callback: @escaping (UIViewController) -> Void){
        self.network.initiateChat(param: param as [String : Any], onSuccess: { roomId in
            // logged in again: a clear() still waiting for the device token removal is dropped
            self.clearGeneration += 1
            self.isClearingUser = false
            UserDefaults.standard.removeObject(forKey: self.pendingClearKey)
            SharedPreferences.saveParam(param: param)
            SharedPreferences.saveRoomId(id: roomId)
            _ = self.qiscus.connect(delegate: self)
            self.updateDeviceToken()
            
            // prepare UI
            let ui = UIChatViewController()
            ui.roomId = roomId
            ui.chatTitle = title
            ui.chatSubtitle = subtitle
           
            if !self.automaticSendMessage.isEmpty{
                ui.automaticSendMessage = self.automaticSendMessage
                self.automaticSendMessage = ""
            }
            
            if self.automaticSendMessageModel != nil {
                ui.automaticSendMessageModel = self.automaticSendMessageModel
                self.automaticSendMessageModel = nil
            }
            
            if !self.manualSendMessage.isEmpty {
                ui.manualSendMessage = self.manualSendMessage
                self.manualSendMessage = ""
            }
            
            callback(ui)
        }, onError: { error in
            debugPrint("failed initiate chat, \(error)")
        })
    }
    
    /// Update device token when initiate chat and relogin
    private func updateDeviceToken() {
        if !self.deviceToken.isEmpty {
            self.register(deviceToken: self.deviceToken, isDevelopment: self.isDevelopment, onSuccess: { (success) in
                //
            }) { (error) in
                //
            }
        }
       
    }
    
    public func register(deviceToken token: String, isDevelopment: Bool = false, onSuccess: @escaping (Bool) -> Void, onError: @escaping (String) -> Void){
        self.deviceToken = token
        self.isDevelopment = isDevelopment
        
        // the session of the user being cleared would get this device token: keep it for the
        // next login instead (updateDeviceToken)
        if self.isClearingUser {
            onError("User is being cleared, the device token is registered on the next chat")
            return
        }
        
        self.qiscus.shared.registerDeviceToken(token: self.deviceToken, isDevelopment: isDevelopment, onSuccess: { (success) in
            onSuccess(success)
        }) { (error) in
            onError(error.message)
        }
    }
    
    public func remove(deviceToken token: String, isDevelopment: Bool = false, onSuccess: @escaping (Bool) -> Void, onError: @escaping (String) -> Void) {
        // call api
        
        if deviceToken.isEmpty == true {
            onError("Device token is empty, please set deviceToken not empty")
        }else{
            self.qiscus.shared.removeDeviceToken(token: token, isDevelopment: isDevelopment, onSuccess: { (success) in
                onSuccess(success)
            }) { (error) in
                onError(error.message)
            }
        }
       
    }
    
    /// Go to Chat user room id. Example when tap notification
    /// - Parameters:
    ///   - id: Room id
    ///   - title: navigation title
    ///   - subtitle: navigation subtitle
    func chatViewController(withRoomId id:String, Title title: String, andSubtitle subtitle: String, callback: @escaping (UIViewController) -> Void) {
        let ui = UIChatViewController()
        ui.roomId = id
        ui.chatTitle = title
        ui.chatSubtitle = subtitle
        callback(ui)
    }
    
    func isMultichannelNotification(userInfo: [AnyHashable : Any]) -> Bool {
        let json = JSON(userInfo)
        print(json)
        guard let payload = json["payload"].dictionary, let app_code = payload["app_code"]?.string else { return false }
        return app_code == self.appID
    }
    
    // MARK : Push Notifications
    func handleNotification(userInfo: [AnyHashable : Any], removePreviousNotif: Bool) {
        let json = JSON(userInfo)
        print(json)
        
        if !isMultichannelNotification(userInfo: userInfo) { return }
        
        if let qiscusEvent = json["qiscus_sdk"].string, qiscusEvent == "post_comment" {
            let roomId = json["qiscus_room_id"].intValue
            if removePreviousNotif {
                self.removeNotification(withRoom: roomId)
            }
        }
        // mybe for another notif
    }
    
    private func removeNotification(withRoom id: Int) {
        // remove all notification in room
        let notif = UNUserNotificationCenter.current()
        notif.getDeliveredNotifications { (n) in
            n.forEach { (notification) in
                let info = notification.request.content.userInfo
                let _json = JSON(info)
                let _roomId = _json["qiscus_room_id"].intValue
                if _roomId == id {
                    // remove notification with identifier for samem room id
                    notif.removeDeliveredNotifications(withIdentifiers: [notification.request.identifier])
                }
            }
        }
    }
    
    func getSessionChat(onSuccess: @escaping(Bool) -> Void, onError: @escaping(String) -> Void){
        self.network.getSessionChat { (session) in
            onSuccess(session)
        } onError: { (error) in
            onError(error)
        }
    }
}

extension QismoManager : QiscusConnectionDelegate {
    public func connectionState(change state: QiscusConnectionState) {
        print("::realtime connection state \(state)")
    }
    
    public func onConnected() {
        print("::realtime connected")
        NotificationCenter.default.post(name: NSNotification.Name(rawValue: "reSubscribeRoom"), object: nil)
    }
    
    public func onReconnecting() {
        print("::realtime reconnecting")
    }
    
    public func onDisconnected(withError err: QError?) {
        print("::realtime disconnected \(err?.message)")
        
        if qiscus.isLogined == true {
            if let roomId = SharedPreferences.getRoomId() {
                qiscus.shared.getChatRoomWithMessages(roomId: roomId) { (chatRoom, message) in
                    
                } onError: { (error) in
                    print("error = \(error.message)")
                }
            }
        }
    }
    
}

public protocol QismoInterceptorDelegate {
    /// interceptor message
    ///
    /// - Parameters:
    ///   - comment: new comment object
    //func interceptBeforeSendMessage(_ message: QMessage) -> QMessage
    
    
    func interceptBeforeSendMessage(_ message: QMessage, onUpdateMessage: @escaping (QMessage) -> Void)
    
}
